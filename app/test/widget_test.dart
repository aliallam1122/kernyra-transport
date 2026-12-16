import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kernyra_transportation/main.dart';
import 'package:kernyra_transportation/data/transport_store.dart';
import 'package:kernyra_transportation/services/device_services.dart';

import 'fixtures.dart';

Future<void> reveal(WidgetTester t, String label) async {
  await Scrollable.ensureVisible(t.element(find.text(label)), alignment: .45);
  await t.pumpAndSettle();
}

void main() {
  Future<TransportStore> open(
    WidgetTester tester, {
    double width = 390,
    bool driver = false,
  }) async {
    CairoClock.initialize();
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fonts = FontLoader('IBMPlex')
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf'));
    await fonts.load();
    final s = TransportStore(
      await SharedPreferences.getInstance(),
      client: MockClient((_) async => throw http.ClientException('offline')),
    )..snapshot = fixture();
    await tester.pumpWidget(KernyraApp(store: s, loadMapTiles: false));
    await tester.pumpAndSettle();
    if (driver) {
      await tester.tap(find.text('سائق'));
      await tester.pumpAndSettle();
    }
    await reveal(tester, 'دخول تجريبي');
    await tester.tap(find.byKey(const Key('demo-enter')));
    await tester.pumpAndSettle();
    return s;
  }

  testWidgets(
    'employee attendance survives navigation and complaint is durably queued on narrow phone',
    (t) async {
      final s = await open(t, width: 320);
      expect(t.takeException(), isNull);
      await reveal(t, 'تأكيد الحضور للرحلة');
      await t.tap(find.text('تأكيد الحضور للرحلة'));
      await t.pumpAndSettle();
      expect(s.trips.first.attendance['e01'], 'confirmed');
      await reveal(t, 'مش هركب النهاردة');
      await t.tap(find.text('مش هركب النهاردة'));
      await t.pumpAndSettle();
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      expect(s.trips.first.attendance['e01'], 'absent');
      await reveal(t, 'شكوى أو ملاحظة');
      await t.tap(find.text('شكوى أو ملاحظة'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).last, 'التكييف لا يعمل');
      await t.tap(find.text('حفظ البلاغ'));
      await t.pumpAndSettle();
      expect(s.outbox.any((e) => e['kind'] == 'complaint'), isTrue);
      await t.tap(find.text('حسابي'));
      await t.pumpAndSettle();
      await reveal(t, 'شكاواي وتقييماتي');
      await t.tap(find.text('شكاواي وتقييماتي'));
      await t.pumpAndSettle();
      expect(find.text('التكييف لا يعمل'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    },
  );
  testWidgets(
    'driver lifecycle enforces final stop and isolates return trip state',
    (t) async {
      final s = await open(t, driver: true);
      await reveal(t, 'بدء الرحلة');
      await t.tap(find.text('بدء الرحلة'));
      await t.pumpAndSettle();
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      expect(s.trips.first.phase, 'running');
      await t.tap(find.text('إنهاء الرحلة'));
      await t.pumpAndSettle();
      expect(s.trips.first.phase, 'running');
      for (var i = 0; i < 4; i++) {
        await reveal(t, 'وصلت');
        await t.tap(find.text('وصلت'));
        await t.pumpAndSettle();
      }
      await reveal(t, 'إنهاء الرحلة');
      await t.tap(find.text('إنهاء الرحلة'));
      await t.pumpAndSettle();
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      expect(s.trips.first.phase, 'completed');
      expect(s.trips.last.phase, 'ready');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    },
  );
}
