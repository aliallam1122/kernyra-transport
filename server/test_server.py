import json
import tempfile
import unittest
from pathlib import Path
from server import Repository, Invalid

class TransportTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.path=Path(self.tmp.name)/'db.sqlite'
        self.repo=Repository(self.path)
        self.snapshot=self.repo.snapshot()
        self.trip=self.snapshot['trips'][0]['id']
        self.n=0
    def tearDown(self):self.tmp.cleanup()
    def event(self,kind,data,actor='driver',eid=None):
        self.n+=1
        event={'id':eid or str(self.n),'trip':self.trip,'kind':kind,'actor':actor,'data':data}
        self.repo.event(event)
        return event
    def current(self):return next(t for t in self.repo.snapshot()['trips'] if t['id']==self.trip)
    def start(self):self.event('phase',{'value':'running'})
    def test_assignments_match_manifest(self):
        self.assertEqual(len(self.snapshot['passengers']),18)
        self.assertEqual({t['shift'] for t in self.snapshot['trips']},{'صباحي','مسائي'})
    def test_attendance_persisted_and_isolated_per_trip(self):
        self.event('attendance',{'value':'confirmed'},'employee')
        other=self.snapshot['trips'][1]['id']
        repo=Repository(self.path)
        trips={t['id']:t for t in repo.snapshot()['trips']}
        self.assertEqual(trips[self.trip]['attendance']['e01'],'confirmed')
        self.assertNotIn('e01',trips[other]['attendance'])
    def test_idempotent_event_and_conflicting_id(self):
        event=self.event('attendance',{'value':'confirmed'},'employee','same')
        self.repo.event(event)
        self.assertEqual(len(self.repo.snapshot()['notices']),1)
        event['data']['value']='absent'
        with self.assertRaises(Invalid):self.repo.event(event)
    def test_trip_lifecycle_requires_ordered_stops(self):
        with self.assertRaises(Invalid):self.event('phase',{'value':'completed'})
        self.start()
        with self.assertRaises(Invalid):self.event('stop',{'index':2})
        with self.assertRaises(Invalid):self.event('phase',{'value':'completed'})
        for i in range(4):self.event('stop',{'index':i})
        self.event('phase',{'value':'completed'})
        with self.assertRaises(Invalid):self.event('phase',{'value':'running'})
    def test_no_location_before_start_or_after_completion(self):
        location={'lat':30.,'lng':31.,'accuracy':5.}
        with self.assertRaises(Invalid):self.event('location',location)
        self.start();self.event('location',location)
        self.assertEqual(self.current()['location']['lat'],30.)
        for i in range(4):self.event('stop',{'index':i})
        self.event('phase',{'value':'completed'})
        self.assertIsNone(self.current()['location'])
        with self.assertRaises(Invalid):self.event('location',location)
    def test_nonfinite_location_rejected(self):
        self.start()
        with self.assertRaises(Invalid):self.event('location',{'lat':float('nan'),'lng':31.,'accuracy':5})
    def test_bus_code_is_static_and_has_no_employee_identity(self):
        value=self.repo.bus_qr('bus04')
        self.assertTrue(value['token'].startswith('KNYBUS1.'))
        self.assertEqual(value['token'], Repository(self.path).bus_qr('bus04')['token'])
        self.assertNotIn('passenger',value)
        self.assertNotEqual(value['token'],self.repo.bus_qr('bus05')['token'])
    def test_employee_scans_without_prior_confirmation(self):
        self.start()
        result=self.repo.self_board(self.trip,self.repo.bus_qr('bus04')['token'])
        self.assertFalse(result['alreadyBoarded'])
        self.assertEqual(self.current()['attendance']['e01'],'confirmed')
        self.assertEqual(self.current()['boardingMethod']['e01'],'employee_scan')
        self.assertEqual(self.current()['boardedAt']['e01'],result['at'])
    def test_unknown_wrong_bus_or_inactive_trip_is_rejected(self):
        code=self.repo.bus_qr('bus04')['token']
        with self.assertRaises(Invalid):self.repo.self_board(self.trip,code)
        self.start()
        with self.assertRaises(Invalid):self.repo.self_board(self.trip,'KNYBUS1.invalid')
        with self.assertRaises(Invalid):self.repo.self_board(self.trip,self.repo.bus_qr('bus05')['token'])
        for i in range(4):self.event('stop',{'index':i})
        self.event('phase',{'value':'completed'})
        with self.assertRaises(Invalid):self.repo.self_board(self.trip,code)
    def test_concurrent_and_repeated_scans_count_once(self):
        from concurrent.futures import ThreadPoolExecutor
        self.start();token=self.repo.bus_qr('bus04')['token']
        with ThreadPoolExecutor(max_workers=5) as pool:
            results=list(pool.map(lambda _:self.repo.self_board(self.trip,token),range(12)))
        self.assertEqual(sum(not r['alreadyBoarded'] for r in results),1)
        self.assertEqual(len({r['at'] for r in results}),1)
        self.assertEqual(self.current()['boarding'],{'e01':'boarded'})
        self.assertEqual(len([n for n in self.repo.snapshot()['notices'] if n['kind']=='boarding']),1)
    def test_driver_manual_entry_remains_an_exception(self):
        self.start();self.event('boarding',{'passenger':'e01','value':'boarded'})
        result=self.repo.self_board(self.trip,self.repo.bus_qr('bus04')['token'])
        self.assertTrue(result['alreadyBoarded']);self.assertEqual(result['method'],'driver')
    def test_one_active_trip_per_bus_and_code_reusable_for_next_trip(self):
        token=self.repo.bus_qr('bus04')['token'];self.start();self.repo.self_board(self.trip,token)
        first=self.trip;self.trip=self.snapshot['trips'][1]['id']
        with self.assertRaises(Invalid):self.start()
        self.trip=first
        for i in range(4):self.event('stop',{'index':i})
        self.event('phase',{'value':'completed'})
        self.trip=self.snapshot['trips'][1]['id'];self.start()
        self.assertFalse(self.repo.self_board(self.trip,token)['alreadyBoarded'])
    def test_stop_sharing_clears_location(self):
        self.start();self.event('location',{'lat':30.,'lng':31.,'accuracy':5.})
        self.event('tracking',{'value':False});self.assertIsNone(self.current()['location'])
    def test_reports_validation_and_storage(self):
        with self.assertRaises(Invalid):self.event('incident',{'type':'delay','minutes':0,'details':'test'})
        self.event('incident',{'type':'delay','minutes':15,'details':'زحمة طريق'})
        self.event('complaint',{'category':'حالة العربية','details':'التكييف لا يعمل'},'employee')
        self.assertEqual(self.current()['delay'],15)
        self.assertEqual(len(self.repo.snapshot()['reports']),2)
    def test_role_and_rating_validation(self):
        with self.assertRaises(Invalid):self.event('phase',{'value':'running'},'employee')
        with self.assertRaises(Invalid):self.event('rating',{'stars':5},'employee')
        self.start()
        for i in range(4):self.event('stop',{'index':i})
        self.event('phase',{'value':'completed'});self.event('rating',{'stars':5},'employee')
        self.assertEqual(self.repo.snapshot()['reports'][0]['data']['stars'],5)

if __name__=='__main__':unittest.main()
