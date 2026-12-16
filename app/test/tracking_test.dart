import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kernyra_transportation/data/transport_store.dart';
import 'package:kernyra_transportation/screens/bus_tracking.dart';
import 'package:kernyra_transportation/services/device_services.dart';
import 'package:kernyra_transportation/theme.dart';

import 'fixtures.dart';

void main() {
  Future<TransportStore> open(
    WidgetTester tester, {
    Map<String, dynamic>? fix,
    bool online = true,
  }) async {
    CairoClock.initialize();
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fonts = FontLoader('IBMPlex')
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf'));
    await fonts.load();
    final store =
        TransportStore(
            await SharedPreferences.getInstance(),
            client: MockClient(
              (_) async => throw http.ClientException('offline'),
            ),
          )
          ..snapshot = fixture()
          ..online = online;
    (store.snapshot['trips'] as List).first['phase'] = 'running';
    (store.snapshot['trips'] as List).first['location'] = fix;
    await tester.pumpWidget(
      MaterialApp(
        theme: Brand.theme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: BusTrackingScreen(
          store: store,
          tripId: store.trips.first.id,
          loadTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets(
    'no invented bus location; preview is opt-in and never alters shared GPS',
    (tester) async {
      final store = await open(tester);
      expect(find.text('في انتظار موقع الباص'), findsOneWidget);
      expect(find.bySemanticsLabel('باص تجريبي'), findsNothing);
      final before = jsonEncode(store.snapshot);
      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('عرض تجريبي لحركة الباص'), findsOneWidget);
      expect(store.trips.first.location, isNull);
      expect(store.outbox, isEmpty);
      expect(jsonEncode(store.snapshot), before);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(find.text('في انتظار موقع الباص'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
  testWidgets(
    'live server position becomes visibly stale, and offline never claims live',
    (tester) async {
      final store = await open(
        tester,
        fix: {
          'lat': 29.97,
          'lng': 31.28,
          'accuracy': 10,
          'at': DateTime.now().toIso8601String(),
        },
      );
      expect(find.text('موقع الباص مباشر'), findsOneWidget);
      (store.snapshot['trips'] as List).first['location']['at'] = DateTime.now()
          .subtract(const Duration(minutes: 3))
          .toIso8601String();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('آخر موقع مسجل للباص'), findsOneWidget);
      (store.snapshot['trips'] as List).first['location']['at'] = DateTime.now()
          .toIso8601String();
      store.online = false;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('بدون اتصال'), findsOneWidget);
      expect(find.text('موقع الباص مباشر'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
}
