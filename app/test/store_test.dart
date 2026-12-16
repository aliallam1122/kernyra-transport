import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kernyra_transportation/data/transport_store.dart';
import 'package:kernyra_transportation/services/device_services.dart';

import 'fixtures.dart';

Future<void> settled(TransportStore s) async {
  while (s.syncing) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    CairoClock.initialize();
    SharedPreferences.setMockInitialValues({});
  });
  test('offline mutation survives restart and replays same id once connection recovers', () async {
    final prefs = await SharedPreferences.getInstance();
    var offline = true;
    final received = <Map<String, dynamic>>[];
    final data = fixture();
    final client = MockClient((r) async {
      if (offline) throw http.ClientException('offline');
      if (r.url.path == '/events') {
        received.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response('{"ok":true}', 200);
      }
      return http.Response(
        jsonEncode(data),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final s = TransportStore(prefs, client: client)..snapshot = fixture();
    final trip = s.trips.first.id;
    await s.mutate(trip, 'attendance', {'value': 'confirmed'}, driver: false);
    await settled(s);
    expect(s.trips.first.attendance['e01'], 'confirmed');
    expect(s.outbox, hasLength(1));
    final original = s.outbox.first['id'];
    final restored = TransportStore(prefs, client: client);
    expect(restored.trips.first.attendance['e01'], 'confirmed');
    expect(restored.outbox.first['id'], original);
    offline = false;
    await restored.sync();
    expect(received.single['id'], original);
    expect(restored.outbox, isEmpty);
    expect(restored.online, isTrue);
    s.dispose();
    restored.dispose();
  });
  test('server rejection removes optimistic state instead of repeating impossible change', () async {
    final prefs = await SharedPreferences.getInstance();
    final data = fixture();
    final client = MockClient(
      (r) async => http.Response(
        r.url.path == '/events'
            ? '{"error":"Trip already completed"}'
            : jsonEncode(data),
        r.url.path == '/events' ? 400 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final s = TransportStore(prefs, client: client)..snapshot = fixture();
    await s.mutate(s.trips.first.id, 'attendance', {
      'value': 'confirmed',
    }, driver: false);
    await settled(s);
    expect(s.outbox, isEmpty);
    expect(s.trips.first.attendance, isEmpty);
    expect(s.error, 'Trip already completed');
    s.dispose();
  });
  test(
    'failed location delivery is not queued or presented as a live update',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final s = TransportStore(
        prefs,
        client: MockClient((_) async => throw http.ClientException('offline')),
      )..snapshot = fixture();
      await expectLater(
        s.sendLocation(s.trips.first.id, 30, 31, 5),
        throwsA(isA<http.ClientException>()),
      );
      expect(s.outbox, isEmpty);
      expect(s.trips.first.location, isNull);
      s.dispose();
    },
  );
  test(
    'employee bus scan sends employee actor and preserves boarding receipt',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final data = fixture();
      final t = (data['trips'] as List).first as Map;
      t['phase'] = 'running';
      final receipt = {
        'passenger': 'e01',
        'alreadyBoarded': false,
        'method': 'employee_scan',
        'at': DateTime.now().toUtc().toIso8601String(),
      };
      final client = MockClient((request) async {
        if (request.url.path == '/self-board') {
          final body = jsonDecode(request.body) as Map;
          expect(body['actor'], 'employee');
          expect(body['token'], 'KNYBUS1.bus04');
          expect(body.containsKey('passenger'), isFalse);
          (t['boarding'] as Map)['e01'] = 'boarded';
          (t['attendance'] as Map)['e01'] = 'confirmed';
          t['boardedAt'] = {'e01': receipt['at']};
          t['boardingMethod'] = {'e01': 'employee_scan'};
          return http.Response(
            jsonEncode(receipt),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final s = TransportStore(prefs, client: client)..snapshot = fixture();
      final message = await s.selfBoard(s.trips.first.id, 'KNYBUS1.bus04');
      expect(message, 'تم تسجيل ركوبك بنجاح');
      expect(s.trips.first.boarded, 1);
      expect(s.trips.first.json['boardedAt']['e01'], receipt['at']);
      final restored = TransportStore(prefs, client: client);
      expect(restored.trips.first.boarded, 1);
      expect(s.outbox, isEmpty);
      s.dispose();
      restored.dispose();
    },
  );
}
