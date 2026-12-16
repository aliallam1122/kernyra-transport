#!/usr/bin/env bash
set -euo pipefail
sdk="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
unit=kernyra-emulator-safe.service
if ! systemctl --user is-active --quiet "$unit"; then
  systemctl --user reset-failed "$unit" 2>/dev/null || true
  systemd-run --user --unit="${unit%.service}" --property=Restart=no \
    "$sdk/emulator/emulator" -avd sawn_pixel -no-snapshot \
    -memory 2048 -cores 2 -gpu swiftshader -feature -Vulkan
fi
for attempt in {1..90}; do
  if [[ $("$sdk/platform-tools/adb" -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; then
    "$sdk/platform-tools/adb" -s emulator-5554 shell input keyevent 82
    "$sdk/platform-tools/adb" -s emulator-5554 shell am start \
      -n com.kernyra.kernyra_transportation/.MainActivity \
      --ez enable-software-rendering true --ez enable-impeller false
    exit 0
  fi
  if ! systemctl --user is-active --quiet "$unit"; then
    journalctl --user -u "$unit" --no-pager -n 12
    exit 1
  fi
  sleep 2
done
echo 'Emulator still booting; inspect systemctl --user status kernyra-emulator-safe.service' >&2
exit 1
