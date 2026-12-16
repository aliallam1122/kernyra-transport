import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kernyra_transportation/data/transport_store.dart';
import 'package:kernyra_transportation/services/device_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    CairoClock.initialize();
    SharedPreferences.setMockInitialValues({});
  });
  test(
    'local demo persists without network and isolates data from pilot',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final store = TransportStore(
        prefs,
        localDemo: true,
        client: MockClient((_) async => throw StateError('No network allowed')),
      );
      expect(store.passengers, hasLength(12));
      final trip = store.trips.firstWhere(
        (t) => t.date == CairoClock.day(DateTime.now()),
      );
      expect(store.trips.any((t) => t.phase == 'completed'), isTrue);
      await store.mutate(trip.id, 'attendance', {
        'value': 'absent',
      }, driver: false);
      await store.sync();
      expect(store.outbox, isEmpty);
      final restored = TransportStore(prefs, localDemo: true);
      expect(
        restored.trips.firstWhere((t) => t.id == trip.id).attendance['e01'],
        'absent',
      );
      final pilot = TransportStore(prefs);
      expect(pilot.trips, isEmpty);
      store.dispose();
      restored.dispose();
      pilot.dispose();
    },
  );
  test('local driver lifecycle, QR deduplication and reports work', () async {
    final store = TransportStore(
      await SharedPreferences.getInstance(),
      localDemo: true,
    );
    final trip = store.trips.firstWhere(
      (t) => t.date == CairoClock.day(DateTime.now()),
    );
    await expectLater(
      store.selfBoard(trip.id, 'KNYDEMO.bus04'),
      throwsA(isA<ApiFailure>()),
    );
    await store.mutate(trip.id, 'phase', {'value': 'running'}, driver: true);
    await store.selfBoard(trip.id, 'KNYDEMO.bus04');
    await store.selfBoard(trip.id, 'KNYDEMO.bus04');
    expect(trip.boarded, 1);
    await expectLater(
      store.mutate(trip.id, 'phase', {'value': 'completed'}, driver: true),
      throwsA(isA<ApiFailure>()),
    );
    for (var i = 0; i < trip.stops.length; i++) {
      await store.mutate(trip.id, 'stop', {'index': i}, driver: true);
    }
    await store.mutate(trip.id, 'phase', {'value': 'completed'}, driver: true);
    await store.mutate(trip.id, 'rating', {'stars': 5}, driver: false);
    expect(store.reports.first['status'], 'demo');
    expect(store.outbox, isEmpty);
    store.dispose();
  });
}
