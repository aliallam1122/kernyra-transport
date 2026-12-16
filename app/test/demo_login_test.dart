import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kernyra_transportation/main.dart';
import 'package:kernyra_transportation/data/transport_store.dart';
import 'package:kernyra_transportation/services/device_services.dart';

import 'fixtures.dart';

Future<void> show(WidgetTester t, String text) async {
  await Scrollable.ensureVisible(t.element(find.text(text)), alignment: .5);
  await t.pumpAndSettle();
}

void main() {
  Future<TransportStore> open(
    WidgetTester t, {
    Map<String, Object> preferences = const {},
  }) async {
    CairoClock.initialize();
    SharedPreferences.setMockInitialValues(preferences);
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final fonts = FontLoader('IBMPlex')
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf'));
    await fonts.load();
    final store = TransportStore(
      await SharedPreferences.getInstance(),
      client: MockClient((_) async {
        fail('Demo login must not call an authentication API');
      }),
    )..snapshot = fixture();
    await t.pumpWidget(KernyraApp(store: store, loadMapTiles: false));
    await t.pumpAndSettle();
    return store;
  }

  testWidgets(
    'demo login accepts arbitrary credentials without transmitting or saving them; logout returns to login',
    (t) async {
      final s = await open(t);
      expect(find.text('مشوارك بيبدأ من هنا'), findsOneWidget);
      await t.enterText(find.byKey(const Key('demo-code')), 'any-user');
      await t.enterText(
        find.byKey(const Key('demo-password')),
        'not-a-real-password',
      );
      await show(t, 'دخول تجريبي');
      await t.tap(find.byKey(const Key('demo-enter')));
      await t.pumpAndSettle();
      expect(find.text('صباح الخير، عمر ☀'), findsOneWidget);
      expect(s.preferences.getString('demo.session.role'), isNull);
      expect(
        s.preferences.getKeys().any(
          (key) =>
              s.preferences.get(key).toString().contains('not-a-real-password'),
        ),
        isFalse,
      );
      await t.tap(find.text('حسابي'));
      await t.pumpAndSettle();
      await show(t, 'تسجيل الخروج');
      await t.tap(find.text('تسجيل الخروج'));
      await t.pumpAndSettle();
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      expect(find.text('مشوارك بيبدأ من هنا'), findsOneWidget);
      expect(find.text('صباح الخير، عمر ☀'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    },
  );
  testWidgets(
    'remembered driver role survives rebuilding, and logout clears it',
    (t) async {
      final s = await open(t);
      await t.tap(find.text('سائق'));
      await t.pumpAndSettle();
      await show(t, 'افتكر الحساب التجريبي على الجهاز');
      await t.tap(find.byType(Checkbox));
      await show(t, 'دخول تجريبي');
      await t.tap(find.byKey(const Key('demo-enter')));
      await t.pumpAndSettle();
      expect(find.text('صباح الخير، محمد ☀'), findsOneWidget);
      expect(s.preferences.getString('demo.session.role'), 'driver');
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await t.pumpWidget(KernyraApp(store: s, loadMapTiles: false));
      await t.pumpAndSettle();
      expect(find.text('صباح الخير، محمد ☀'), findsOneWidget);
      await t.tap(find.text('حسابي'));
      await t.pumpAndSettle();
      await show(t, 'تسجيل الخروج');
      await t.tap(find.text('تسجيل الخروج'));
      await t.pumpAndSettle();
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      expect(s.preferences.getString('demo.session.role'), isNull);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    },
  );
  testWidgets(
    'empty inputs stay on login with validation instead of opening an account',
    (t) async {
      final s = await open(t);
      await t.enterText(find.byKey(const Key('demo-code')), '');
      await t.enterText(find.byKey(const Key('demo-password')), '');
      await show(t, 'دخول تجريبي');
      await t.tap(find.byKey(const Key('demo-enter')));
      await t.pumpAndSettle();
      expect(find.text('اكتب أي كود للتجربة'), findsOneWidget);
      expect(find.text('اكتب أي كلمة مرور للتجربة'), findsOneWidget);
      expect(find.text('الرئيسية'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    },
  );
}
