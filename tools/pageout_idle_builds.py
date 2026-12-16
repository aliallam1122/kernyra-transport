#!/usr/bin/env python3
"""One-shot page-out of idle current-user Gradle/Kotlin daemons only.
Does not stop programs, change sysctls, or touch emulator/editor/browser memory.
Requires root / CAP_SYS_NICE. Report VmRSS/VmSwap, not advised bytes as savings.
"""
import ctypes
import os
import re
import time
from pathlib import Path

OWNER = 1000
BUDGET = 2 * 1024**3
class IOVec(ctypes.Structure):
    _fields_ = [('base', ctypes.c_void_p), ('length', ctypes.c_size_t)]
libc = ctypes.CDLL(None, use_errno=True)
advise = libc.process_madvise
advise.argtypes = [ctypes.c_int, ctypes.POINTER(IOVec), ctypes.c_size_t, ctypes.c_int, ctypes.c_uint]
advise.restype = ctypes.c_ssize_t

def ticks(p):
    fields = (p / 'stat').read_text().rsplit(')', 1)[1].split()
    return int(fields[11]) + int(fields[12])

def status(p):
    return '; '.join(line.strip() for line in (p / 'status').read_text().splitlines() if line.startswith(('VmRSS:', 'VmSwap:')))

def run():
    if os.geteuid() != 0:
        raise SystemExit('Administrator authentication is required.')
    remaining = BUDGET
    for p in Path('/proc').iterdir():
        try:
            if not p.name.isdigit() or p.stat().st_uid != OWNER:
                continue
            cmd = (p / 'cmdline').read_bytes()
            if b'GradleDaemon' not in cmd and b'KotlinCompileDaemon' not in cmd:
                continue
            before_ticks = ticks(p)
            time.sleep(1)
            if ticks(p) - before_ticks > 2:
                print(f'Skipping active build daemon {p.name}', flush=True)
                continue
            fd = os.pidfd_open(int(p.name))
            try:
                before = status(p)
                regions = []
                current = None
                for line in (p / 'smaps').read_text().splitlines():
                    m = re.match(r'^([0-9a-f]+)-([0-9a-f]+)\s+(\S+)\s+\S+\s+\S+\s+\S+\s*(.*)$', line)
                    if m:
                        current = {'start': int(m[1],16), 'end': int(m[2],16), 'eligible': m[3] == 'rw-p' and (not m[4] or m[4] == '[heap]'), 'rss': 0, 'anonymous': 0, 'locked': 0}
                        regions.append(current)
                    elif current:
                        for key in ('Rss', 'Anonymous', 'Locked'):
                            if line.startswith(key + ':'):
                                current[key.lower()] = int(line.split()[1])
                for region in sorted(regions, key=lambda x:x['rss'], reverse=True):
                    if not region['eligible'] or region['locked'] or region['rss'] < 1024 or region['anonymous'] < region['rss'] * .8 or remaining <= 0:
                        continue
                    length = min(region['end']-region['start'], remaining)
                    length -= length % 4096
                    if not length:
                        continue
                    vector = IOVec(region['start'], length)
                    result = advise(fd, ctypes.byref(vector), 1, 21, 0)  # MADV_PAGEOUT
                    if result < 0:
                        err = ctypes.get_errno()
                        print(f'Page-out refused for PID {p.name}: {os.strerror(err)}', flush=True)
                        break
                    remaining -= length
                print(f'PID {p.name}: before {before}; after {status(p)}', flush=True)
            finally:
                os.close(fd)
        except (FileNotFoundError, ProcessLookupError, PermissionError):
            continue
    print('Finished. Actual paging decisions remain with the kernel.', flush=True)
if __name__ == '__main__':
    run()
