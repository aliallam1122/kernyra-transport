#!/usr/bin/env python3
"""Loopback-only pilot API. Seeded assignments, no login/admin by request."""
import argparse
from contextlib import contextmanager
import json
import math
import os
import secrets
import sqlite3
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse
from zoneinfo import ZoneInfo

CAIRO = ZoneInfo('Africa/Cairo')
STOPS = [
    {'name': 'ميدان دجلة', 'lat': 29.9638, 'lng': 31.2711},
    {'name': 'شارع النصر', 'lat': 29.9790, 'lng': 31.2790},
    {'name': 'زهراء المعادي', 'lat': 29.9871, 'lng': 31.3061},
    {'name': 'مقر الشركة', 'lat': 30.0266, 'lng': 31.4900},
]
NAMES = ['عمر أحمد', 'سارة محمد', 'أحمد علي', 'منى حسن', 'يوسف محمود', 'نور إبراهيم', 'حسن مصطفى', 'هبة علي', 'ريم حسن', 'كريم محمد', 'مريم أحمد', 'زياد محمود', 'دينا سمير', 'أحمد حسن', 'مي علي', 'علي محمود', 'ليلى أحمد', 'إسلام خالد']
PASSENGERS = [{'id': f'e{i+1:02}', 'name': name, 'stop': 0 if i < 6 else 1 if i < 11 else 2} for i, name in enumerate(NAMES)]

class Invalid(ValueError):
    pass

def text(value, maximum=1500):
    if not isinstance(value, str) or not value.strip() or len(value.strip()) > maximum:
        raise Invalid('النص مطلوب أو أطول من الحد المسموح')
    return value.strip()

class Repository:
    def __init__(self, path):
        self.path = str(path)
        with self.connect() as db:
            db.executescript('''
                PRAGMA journal_mode=WAL;
                CREATE TABLE IF NOT EXISTS trips(id TEXT PRIMARY KEY, data TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS events(id TEXT PRIMARY KEY, request TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS notices(id TEXT PRIMARY KEY, data TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY, data TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS config(key TEXT PRIMARY KEY, value TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS vehicles(id TEXT PRIMARY KEY, token TEXT UNIQUE NOT NULL, data TEXT NOT NULL);
            ''')
            for vehicle in ({'id':'bus04','name':'باص خط ٠٤','plate':'أ ب ج ١٢٣٤','capacity':22}, {'id':'bus05','name':'باص خط ٠٥','plate':'د هـ و ٥٦٧٨','capacity':55}):
                db.execute('INSERT OR IGNORE INTO vehicles VALUES(?,?,?)', (vehicle['id'], 'KNYBUS1.'+secrets.token_urlsafe(32), json.dumps(vehicle)))
            # Preserve existing trip state while assigning the pilot fleet identity.
            for row in db.execute('SELECT id,data FROM trips').fetchall():
                t=json.loads(row['data'])
                if 'busId' not in t:
                    t['busId']='bus04'
                    db.execute('UPDATE trips SET data=? WHERE id=?',(json.dumps(t),row['id']))
    @contextmanager
    def connect(self):
        db = sqlite3.connect(self.path, timeout=15)
        db.row_factory = sqlite3.Row
        try:
            with db:
                yield db
        finally:
            db.close()
    def seed(self):
        today = datetime.now(CAIRO).date()
        with self.connect() as db:
            for day in range(-7, 8):
                date = today + timedelta(days=day)
                if date.weekday() in (4, 5):
                    continue
                for shift in ('صباحي', 'مسائي'):
                    for returning in (False, True):
                        hour = (17 if returning else 7) if shift == 'صباحي' else (23 if returning else 17)
                        when = datetime.combine(date, datetime.min.time(), CAIRO).replace(hour=hour, minute=30 if returning else 45)
                        suffix = ('pm' if returning else 'am') + ('-night' if shift == 'مسائي' else '')
                        trip = {'id': f'{date}-{suffix}', 'date': str(date), 'departure': when.isoformat(), 'returning': returning, 'shift': shift, 'line': '٠٤', 'capacity': 22, 'busId': 'bus04', 'phase': 'ready', 'stopIndex': -1, 'stops': list(reversed(STOPS)) if returning else STOPS, 'attendance': {}, 'boarding': {}, 'delay': 0, 'location': None}
                        db.execute('INSERT OR IGNORE INTO trips VALUES(?,?)', (trip['id'], json.dumps(trip)))
    def snapshot(self):
        self.seed()
        start = str(datetime.now(CAIRO).date() - timedelta(days=7))
        with self.connect() as db:
            trips = [json.loads(r['data']) for r in db.execute('SELECT data FROM trips ORDER BY id')]
            return {'trips': [t for t in trips if t['date'] >= start], 'passengers': PASSENGERS, 'notices': [json.loads(r[0]) for r in db.execute('SELECT data FROM notices ORDER BY rowid DESC LIMIT 100')], 'reports': [json.loads(r[0]) for r in db.execute('SELECT data FROM reports ORDER BY rowid DESC LIMIT 100')], 'serverTime': datetime.now(CAIRO).isoformat()}
    def event(self, event):
        eid, tripid, kind = text(event.get('id'), 150), text(event.get('trip'), 50), text(event.get('kind'), 40)
        actor, data = event.get('actor'), event.get('data')
        if actor not in ('employee', 'driver') or not isinstance(data, dict):
            raise Invalid('طلب غير صالح')
        serial = json.dumps(event, sort_keys=True)
        with self.connect() as db:
            db.execute('BEGIN IMMEDIATE')
            prior = db.execute('SELECT request FROM events WHERE id=?', (eid,)).fetchone()
            if prior:
                if prior[0] != serial:
                    raise Invalid('معرّف العملية مستخدم لطلب مختلف')
                return
            row = db.execute('SELECT data FROM trips WHERE id=?', (tripid,)).fetchone()
            if not row:
                raise Invalid('الرحلة غير موجودة')
            t = json.loads(row[0]); label = None
            if kind == 'attendance' and actor == 'employee':
                if t['phase'] == 'completed' or t['boarding'].get('e01') == 'boarded':
                    raise Invalid('لا يمكن تغيير الحضور بعد الركوب أو انتهاء الرحلة')
                if data.get('value') not in ('confirmed', 'absent', 'none'):
                    raise Invalid('حالة حضور غير صالحة')
                t['attendance']['e01'] = data['value']; label = 'تم تحديث حضور الموظف'
            elif kind == 'boarding' and actor == 'driver':
                if t['phase'] != 'running':
                    raise Invalid('ابدأ الرحلة قبل تسجيل الركوب')
                passenger = data.get('passenger')
                if passenger not in {p['id'] for p in PASSENGERS} or data.get('value') not in ('boarded', 'absent', 'pending'):
                    raise Invalid('بيانات الركوب غير صالحة')
                t['boarding'][passenger] = data['value']
                if data['value']=='boarded':
                    t.setdefault('boardedAt',{}).setdefault(passenger,datetime.now(CAIRO).isoformat())
                    t.setdefault('boardingMethod',{})[passenger]='driver'
                else:
                    t.setdefault('boardedAt',{}).pop(passenger,None)
                    t.setdefault('boardingMethod',{}).pop(passenger,None)
                label = 'تم تحديث سجل الركوب'
            elif kind == 'phase' and actor == 'driver':
                value = data.get('value')
                if (t['phase'], value) not in (('ready', 'running'), ('running', 'completed')):
                    raise Invalid('تغيير حالة الرحلة غير مسموح')
                if value == 'completed' and t['stopIndex'] < len(t['stops']) - 1:
                    raise Invalid('أكمل الوصول للمحطة الأخيرة أولًا')
                if value == 'running':
                    for other in db.execute('SELECT id,data FROM trips WHERE id!=?',(tripid,)):
                        active=json.loads(other['data'])
                        if active.get('busId','bus04')==t.get('busId','bus04') and active['phase']=='running':
                            raise Invalid('الباص مرتبط برحلة جارية بالفعل؛ أنهِ الرحلة السابقة أولًا')
                t['phase'] = value
                if value == 'completed':
                    t['location'] = None
                label = 'بدأت الرحلة' if value == 'running' else 'اكتملت الرحلة'
            elif kind == 'stop' and actor == 'driver':
                if t['phase'] != 'running' or type(data.get('index')) is not int or data['index'] != t['stopIndex'] + 1 or data['index'] >= len(t['stops']):
                    raise Invalid('يجب تسجيل المحطات بالترتيب أثناء الرحلة')
                t['stopIndex'] = data['index']; label = 'وصلت العربية إلى ' + t['stops'][t['stopIndex']]['name']
            elif kind == 'tracking' and actor == 'driver':
                if data.get('value') is not False:
                    raise Invalid('عملية مشاركة موقع غير صالحة')
                t['location'] = None
            elif kind == 'location' and actor == 'driver':
                lat, lng, accuracy = data.get('lat'), data.get('lng'), data.get('accuracy')
                if t['phase'] != 'running' or not all(type(v) in (int, float) and math.isfinite(v) for v in (lat, lng, accuracy)) or not -90 <= lat <= 90 or not -180 <= lng <= 180 or accuracy < 0:
                    raise Invalid('موقع غير صالح أو الرحلة غير جارية')
                # Time is server stamped; old queued positions are not accepted by the client.
                t['location'] = {'lat': lat, 'lng': lng, 'accuracy': accuracy, 'at': datetime.now(CAIRO).isoformat()}
            elif kind in ('incident', 'complaint', 'rating'):
                if kind == 'incident':
                    if actor != 'driver' or t['phase'] == 'completed' or data.get('type') not in ('delay', 'breakdown'):
                        raise Invalid('بلاغ غير صالح')
                    if data['type'] == 'delay':
                        if type(data.get('minutes')) is not int or not 1 <= data['minutes'] <= 180:
                            raise Invalid('التأخير من ١ إلى ١٨٠ دقيقة')
                        t['delay'] = data['minutes']
                    label = 'تأخير في الرحلة' if data['type'] == 'delay' else 'تم تسجيل عطل بالعربية'
                elif kind == 'rating':
                    if actor != 'employee' or t['phase'] != 'completed' or type(data.get('stars')) is not int or not 1 <= data['stars'] <= 5:
                        raise Invalid('التقييم بعد انتهاء الرحلة من ١ إلى ٥')
                    label = 'تم حفظ تقييم الرحلة'
                else:
                    if actor != 'employee' or data.get('category') not in ('تأخير', 'سلوك السائق', 'نقطة الركوب', 'حالة العربية', 'أخرى'):
                        raise Invalid('نوع الشكوى غير صالح')
                    label = 'تم استلام الشكوى'
                if kind != 'rating':
                    text(data.get('details'))
                report = {'id': eid, 'trip': tripid, 'kind': kind, 'actor': actor, 'data': data, 'status': 'received', 'at': datetime.now(CAIRO).isoformat()}
                db.execute('INSERT INTO reports VALUES(?,?)', (eid, json.dumps(report)))
            else:
                raise Invalid('نوع العملية غير مسموح لهذا الدور')
            db.execute('UPDATE trips SET data=? WHERE id=?', (json.dumps(t), tripid))
            db.execute('INSERT INTO events VALUES(?,?)', (eid, serial))
            if label:
                notice = {'id': eid, 'trip': tripid, 'title': label, 'kind': kind, 'actor': actor, 'at': datetime.now(CAIRO).isoformat()}
                db.execute('INSERT INTO notices VALUES(?,?)', (eid, json.dumps(notice)))
    def bus_qr(self, bus):
        with self.connect() as db:
            row=db.execute('SELECT token,data FROM vehicles WHERE id=?',(bus,)).fetchone()
            if not row:
                raise Invalid('الباص غير موجود')
            return {**json.loads(row['data']), 'token':row['token']}

    def self_board(self, trip, token):
        token=text(token,200)
        with self.connect() as db:
            db.execute('BEGIN IMMEDIATE')
            vehicle=db.execute('SELECT id FROM vehicles WHERE token=?',(token,)).fetchone()
            if not vehicle:
                raise Invalid('ده مش كود باص مسجّل في KERNYRA')
            row=db.execute('SELECT data FROM trips WHERE id=?',(trip,)).fetchone()
            if not row:
                raise Invalid('الرحلة غير موجودة')
            t=json.loads(row['data'])
            if t.get('busId','bus04')!=vehicle['id']:
                raise Invalid('ده باص مختلف عن الباص المخصص لرحلتك')
            if t['phase']!='running':
                raise Invalid('التسجيل الذاتي متاح أثناء الرحلة الجارية فقط')
            # The pilot has one fixed employee identity e01; no identity is accepted from QR/client.
            passenger='e01'
            if t['boarding'].get(passenger)=='boarded':
                return {'passenger':passenger,'alreadyBoarded':True,'at':t.get('boardedAt',{}).get(passenger),'method':t.get('boardingMethod',{}).get(passenger,'driver')}
            if sum(v=='boarded' for v in t['boarding'].values())>=t['capacity']:
                raise Invalid('عدد الركاب وصل لسعة الباص')
            at=datetime.now(CAIRO).isoformat()
            t['boarding'][passenger]='boarded'
            t['attendance'][passenger]='confirmed'
            t.setdefault('boardedAt',{})[passenger]=at
            t.setdefault('boardingMethod',{})[passenger]='employee_scan'
            db.execute('UPDATE trips SET data=? WHERE id=?',(json.dumps(t),trip))
            eid='selfboard-'+trip+'-'+passenger
            notice={'id':eid,'trip':trip,'title':'تم تسجيل ركوب عمر أحمد ذاتيًا','kind':'boarding','actor':'employee','at':at}
            # Driver corrections followed by a new scan update the receipt without duplicates.
            db.execute('INSERT OR REPLACE INTO notices VALUES(?,?)',(eid,json.dumps(notice)))
            return {'passenger':passenger,'alreadyBoarded':False,'at':at,'method':'employee_scan'}

class Handler(BaseHTTPRequestHandler):
    repo = None
    def log_message(self, fmt, *args):
        print(f'{self.command} {urlparse(self.path).path} {args[1] if len(args)>1 else ""}', flush=True)
    def send(self, code, value):
        body = json.dumps(value, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        origin = self.headers.get('Origin', '')
        if re_local_origin(origin):
            self.send_header('Access-Control-Allow-Origin', origin)
            self.send_header('Vary', 'Origin')
        self.end_headers(); self.wfile.write(body)
    def do_OPTIONS(self):
        self.send_response(204)
        origin = self.headers.get('Origin','')
        if re_local_origin(origin):
            self.send_header('Access-Control-Allow-Origin',origin)
        self.send_header('Access-Control-Allow-Headers','Content-Type')
        self.send_header('Access-Control-Allow-Methods','GET, POST, OPTIONS')
        self.end_headers()
    def do_GET(self):
        u = urlparse(self.path)
        try:
            if u.path == '/health':
                self.send(200, {'status':'ok','mode':'local-pilot-no-login'})
            elif u.path == '/snapshot':
                self.send(200, self.repo.snapshot())
            elif u.path == '/bus-qr':
                self.send(200, self.repo.bus_qr(parse_qs(u.query).get('bus',[''])[0]))
            else:
                self.send(404, {'error':'المسار غير موجود'})
        except Invalid as e:
            self.send(400, {'error': str(e)})
    def do_POST(self):
        try:
            n = int(self.headers.get('Content-Length','0'))
            if not 0 < n <= 16384:
                raise Invalid('حجم الطلب غير صالح')
            data = json.loads(self.rfile.read(n))
            if not isinstance(data, dict):
                raise Invalid('طلب غير صالح')
            if self.path == '/events':
                self.repo.event(data); self.send(200, {'ok':True})
            elif self.path == '/self-board':
                if data.get('actor') != 'employee':
                    raise Invalid('المسح الذاتي مخصص لواجهة الموظف')
                self.send(200, self.repo.self_board(text(data.get('trip'),50),text(data.get('token'),200)))
            else:
                self.send(404, {'error':'المسار غير موجود'})
        except (Invalid, json.JSONDecodeError, ValueError) as e:
            self.send(400, {'error':str(e)})

def re_local_origin(origin):
    u = urlparse(origin)
    return u.scheme == 'http' and u.hostname in ('localhost','127.0.0.1')

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--port',type=int,default=8787)
    parser.add_argument('--database',default=str(Path(__file__).parent/'runtime'/'transport.sqlite'))
    args = parser.parse_args()
    Path(args.database).parent.mkdir(parents=True,exist_ok=True)
    Handler.repo = Repository(args.database); Handler.repo.seed()
    print(f'Local pilot API on http://127.0.0.1:{args.port}',flush=True)
    ThreadingHTTPServer(('127.0.0.1',args.port),Handler).serve_forever()
if __name__ == '__main__':
    main()
