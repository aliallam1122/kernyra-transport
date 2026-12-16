import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../data/transport_store.dart';

abstract final class CairoClock {
  static void initialize() => tzdata.initializeTimeZones();
  static tz.TZDateTime now() =>
      tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
  static tz.TZDateTime from(DateTime date) =>
      tz.TZDateTime.from(date, tz.getLocation('Africa/Cairo'));
  static String day(DateTime date) =>
      from(date).toIso8601String().substring(0, 10);
  static String time(DateTime date) {
    final d = from(date);
    return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'ص' : 'م'}';
  }
}

class DeviceServices extends ChangeNotifier {
  DeviceServices(this.store);
  final TransportStore store;
  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<Position>? _positions;
  String? trackingTrip;
  String? error;
  bool ready = false;
  bool _sending = false;
  String? _scheduleFingerprint;
  Set<String> _known = {};
  bool _baseline = false;
  static const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'trips',
      'تنبيهات الرحلات',
      channelDescription: 'مواعيد الرحلات وتحديثاتها',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );
  Future<void> initialize() async {
    if (kIsWeb) return;
    try {
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_bus'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      );
      ready = true;
    } catch (_) {
      error = 'تنبيهات الجهاز غير متاحة حاليًا';
    }
    store.addListener(_onUpdate);
  }

  Future<bool> enableNotifications(bool enabled) async {
    if (!enabled) {
      await store.setNotifications(false);
      if (ready) await plugin.cancelAll();
      return true;
    }
    if (!ready) {
      error = 'تنبيهات الجهاز غير متاحة على المنصة الحالية';
      notifyListeners();
      return false;
    }
    bool allowed = false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      allowed =
          await plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      allowed =
          await plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    await store.setNotifications(allowed);
    _scheduleFingerprint = null;
    _onUpdate();
    return allowed;
  }

  bool _updating = false;
  void _onUpdate() {
    if (_updating) return;
    _updating = true;
    _update()
        .catchError((Object e) {
          error = 'تعذّر تحديث تنبيهات الجهاز؛ راجع الصلاحيات';
          notifyListeners();
        })
        .whenComplete(() => _updating = false);
  }

  Future<void> _update() async {
    if (trackingTrip != null &&
        !store.trips.any((t) => t.id == trackingTrip && t.phase == 'running')) {
      await stopTracking();
    }
    if (!store.online) return;
    final ids = store.notices.map((n) => n['id'] as String).toSet();
    final unseen = store.notices.where((n) => !_known.contains(n['id']));
    if (_baseline && ready && store.notifications) {
      for (final n in unseen) {
        if (n['kind'] == 'complaint' || n['kind'] == 'rating') continue;
        await _show(
          n['id'] as String,
          n['title'] as String,
          'افتح التطبيق لمتابعة تفاصيل رحلتك',
        );
      }
    }
    _known = ids;
    _baseline = true;
    if (ready && store.notifications) {
      final planned = store.trips
          .where(
            (t) => t.phase == 'ready' && t.departure.isAfter(DateTime.now()),
          )
          .take(14)
          .toList();
      final fingerprint = planned.map((t) => '${t.id}:${t.phase}').join(',');
      if (_scheduleFingerprint != fingerprint) {
        _scheduleFingerprint = fingerprint;
        await plugin.cancelAllPendingNotifications();
        for (final t in planned) {
          final when = t.departure.subtract(const Duration(minutes: 5));
          if (when.isAfter(DateTime.now())) {
            await plugin.zonedSchedule(
              id: _id(t.id),
              title: 'رحلتك بعد ٥ دقايق',
              body: '${t.title} • خط ٠٤',
              scheduledDate: CairoClock.from(when),
              notificationDetails: details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            );
          }
        }
      }
      for (final t in store.trips.where((t) => t.phase == 'running')) {
        final l = t.location;
        if (l == null) continue;
        final age = DateTime.now()
            .difference(DateTime.parse(l['at'] as String))
            .inSeconds;
        final stop = t.stops.firstWhere(
          (s) => s['name'] == store.employeeStop,
          orElse: () => t.stops.first,
        );
        if (age >= 0 &&
            age <= 60 &&
            (l['accuracy'] as num) <= 100 &&
            Geolocator.distanceBetween(
                  (l['lat'] as num).toDouble(),
                  (l['lng'] as num).toDouble(),
                  (stop['lat'] as num).toDouble(),
                  (stop['lng'] as num).toDouble(),
                ) <
                500 &&
            !(store.preferences.getBool('arrival.${t.id}') ?? false)) {
          await store.preferences.setBool('arrival.${t.id}', true);
          await _show(
            'arrival.${t.id}',
            'العربية قربت منك',
            'اتجه لنقطة الركوب: ${store.employeeStop}',
          );
        }
      }
    }
  }

  int _id(String id) =>
      id.codeUnits.fold(17, (a, b) => (a * 31 + b) & 0x7fffffff);
  Future<void> _show(String id, String title, String body) async {
    try {
      await plugin.show(
        id: _id(id),
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {
      error = 'تعذّر عرض تنبيه على الجهاز';
      notifyListeners();
    }
  }

  Future<void> startTracking(Trip trip) async {
    if (trip.phase != 'running') throw const ApiFailure('ابدأ الرحلة أولًا');
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ApiFailure('شغّل خدمة الموقع من إعدادات الجهاز');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const ApiFailure(
        'صلاحية الموقع مرفوضة دائمًا؛ فعّلها من إعدادات التطبيق',
      );
    }
    if (permission == LocationPermission.denied) {
      throw const ApiFailure('مشاركة الموقع تحتاج السماح باستخدام موقعك');
    }
    await stopTracking();
    trackingTrip = trip.id;
    error = null;
    LocationSettings settings = const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'KERNYRA • مشاركة موقع الرحلة',
          notificationText: 'موقعك بيتشارك أثناء الرحلة. أوقفه من التطبيق.',
          enableWakeLock: true,
        ),
      );
    }
    _positions = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          (p) async {
            if (_sending || trackingTrip == null) return;
            _sending = true;
            try {
              await store.sendLocation(
                trip.id,
                p.latitude,
                p.longitude,
                p.accuracy,
              );
              error = null;
            } catch (_) {
              error = 'تعذّر إرسال الموقع؛ بيتحدّث مع رجوع الاتصال';
            }
            _sending = false;
            notifyListeners();
          },
          onError: (Object e) {
            error = 'تعذّر قراءة الموقع. راجع الصلاحيات وخدمة GPS.';
            stopTracking();
          },
        );
    notifyListeners();
  }

  Future<void> stopTracking() async {
    final previousTrip = trackingTrip;
    trackingTrip = null;
    await _positions?.cancel();
    _positions = null;
    if (previousTrip != null) {
      await store.mutate(previousTrip, 'tracking', {
        'value': false,
      }, driver: true);
    }
    notifyListeners();
  }

  Future<void> directions(Map<String, dynamic> stop) async {
    final u = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${stop['lat']},${stop['lng']}',
      'travelmode': 'driving',
    });
    if (!await launchUrl(u, mode: LaunchMode.externalApplication)) {
      throw const ApiFailure('تعذّر فتح تطبيق الخرائط');
    }
  }

  @override
  void dispose() {
    store.removeListener(_onUpdate);
    _positions?.cancel();
    super.dispose();
  }
}
