import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_data.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class Trip {
  Trip(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get busId => json['busId'] as String? ?? 'bus04';
  String get date => json['date'] as String;
  bool get returning => json['returning'] == true;
  String get phase => json['phase'] as String;
  int get stopIndex => json['stopIndex'] as int;
  List<Map<String, dynamic>> get stops => (json['stops'] as List)
      .map((v) => Map<String, dynamic>.from(v as Map))
      .toList();
  Map<String, dynamic> get attendance =>
      json['attendance'] as Map<String, dynamic>;
  Map<String, dynamic> get boarding => json['boarding'] as Map<String, dynamic>;
  Map<String, dynamic>? get location => json['location'] == null
      ? null
      : Map<String, dynamic>.from(json['location'] as Map);
  DateTime get departure => DateTime.parse(json['departure'] as String);
  int get delay => json['delay'] as int;
  String get title =>
      returning ? 'التجمع الخامس ← المعادي' : 'المعادي ← التجمع الخامس';
  int get boarded => boarding.values.where((v) => v == 'boarded').length;
}

String defaultApiBase() {
  const configured = String.fromEnvironment('API_BASE');
  if (configured.isNotEmpty) return configured;
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8787'
      : 'http://127.0.0.1:8787';
}

class TransportStore extends ChangeNotifier {
  TransportStore(
    this.preferences, {
    http.Client? client,
    String? baseUrl,
    this.localDemo = false,
  }) : client = client ?? http.Client(),
       baseUrl =
           baseUrl ?? preferences.getString('apiBase') ?? defaultApiBase() {
    try {
      final raw = preferences.getString(storageKey);
      if (raw != null) {
        final saved = jsonDecode(raw) as Map<String, dynamic>;
        snapshot = Map<String, dynamic>.from(saved['snapshot'] as Map);
        outbox = (saved['outbox'] as List)
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();
      }
    } catch (_) {
      error = 'تعذّر قراءة البيانات المحفوظة. اتصل بالخدمة لاستعادتها.';
    }
    if (localDemo) {
      final seed = demoData();
      final today = (seed['trips'] as List)[12]['date'];
      if (!(snapshot['trips'] as List).any((t) => t['date'] == today)) {
        snapshot = seed;
        outbox = [];
      }
      online = true;
    }
  }
  final bool localDemo;
  String get storageKey => localDemo ? 'transport.demo.v1' : 'transport.v2';
  final SharedPreferences preferences;
  final http.Client client;
  String baseUrl;
  Map<String, dynamic> snapshot = {
    'trips': <dynamic>[],
    'passengers': <dynamic>[],
    'notices': <dynamic>[],
    'reports': <dynamic>[],
  };
  List<Map<String, dynamic>> outbox = [];
  bool syncing = false, online = false;
  String? error;
  Timer? _timer;
  Future<void> _writes = Future.value();
  bool get notifications => preferences.getBool('notifications') ?? false;
  String get shift => preferences.getString('shift') ?? 'صباحي';
  List<Trip> get trips =>
      (snapshot['trips'] as List)
          .map((v) => Trip(Map<String, dynamic>.from(v as Map)))
          .toList()
        ..sort((a, b) => a.departure.compareTo(b.departure));
  List<Map<String, dynamic>> get passengers => (snapshot['passengers'] as List)
      .map((v) => Map<String, dynamic>.from(v as Map))
      .toList();
  List<Map<String, dynamic>> get notices => (snapshot['notices'] as List)
      .map((v) => Map<String, dynamic>.from(v as Map))
      .toList();
  List<Map<String, dynamic>> get reports => (snapshot['reports'] as List)
      .map((v) => Map<String, dynamic>.from(v as Map))
      .toList();
  Set<String> get read =>
      (preferences.getStringList('readNotices') ?? []).toSet();
  String get employeeStop => preferences.getString('pickup') ?? 'ميدان دجلة';
  void start() {
    sync();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => sync());
  }

  Uri uri(String path) => Uri.parse('$baseUrl$path');
  Future<http.Response> _get(String path) =>
      client.get(uri(path)).timeout(const Duration(seconds: 5));
  Future<http.Response> _post(String path, Map<String, dynamic> data) => client
      .post(
        uri(path),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(data),
      )
      .timeout(const Duration(seconds: 5));
  Map<String, dynamic> _decode(http.Response r) {
    final data = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(r.bodyBytes)) as Map,
    );
    if (r.statusCode != 200) {
      throw ApiFailure(data['error']?.toString() ?? 'تعذّر تنفيذ الطلب');
    }
    return data;
  }

  Future<void> _persist() {
    final encoded = jsonEncode({'snapshot': snapshot, 'outbox': outbox});
    _writes = _writes.catchError((_) {}).then((_) async {
      if (!await preferences.setString(storageKey, encoded)) {
        throw const ApiFailure('تعذّر حفظ البيانات على الجهاز');
      }
    });
    return _writes;
  }

  Future<void> sync() async {
    if (syncing) return;
    if (localDemo) {
      await _persist();
      notifyListeners();
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      // Replay in original order. A rejected mutation must not poison the queue.
      while (outbox.isNotEmpty) {
        final event = outbox.first;
        final r = await _post('/events', event);
        if (r.statusCode == 400) {
          error = _decodeError(r);
        } else {
          _decode(r);
        }
        outbox.removeAt(0);
        await _persist();
      }
      final data = _decode(await _get('/snapshot'));
      snapshot = data;
      online = true;
      for (final event in outbox) {
        _apply(event);
      }
      await _persist();
    } on ApiFailure catch (e) {
      error = e.message;
      online = true;
    } catch (_) {
      online = false;
    }
    syncing = false;
    notifyListeners();
  }

  String _decodeError(http.Response r) {
    try {
      return (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['error'] as String;
    } catch (_) {
      return 'الخدمة رفضت العملية';
    }
  }

  Future<void> mutate(
    String trip,
    String kind,
    Map<String, dynamic> data, {
    required bool driver,
  }) async {
    if (localDemo) {
      final t = trips.where((t) => t.id == trip).firstOrNull;
      if (t == null) throw const ApiFailure('الرحلة غير موجودة');
      if (kind == 'phase') {
        final value = data['value'];
        if (!driver ||
            !((t.phase == 'ready' && value == 'running') ||
                (t.phase == 'running' && value == 'completed'))) {
          throw const ApiFailure('تغيير حالة الرحلة غير مسموح');
        }
        if (value == 'running' &&
            trips.any(
              (other) => other.phase == 'running' && other.busId == t.busId,
            )) {
          throw const ApiFailure('أنهِ الرحلة الجارية أولًا');
        }
        if (value == 'completed' && t.stopIndex < t.stops.length - 1) {
          throw const ApiFailure('أكمل الوصول للمحطة الأخيرة أولًا');
        }
      } else if (kind == 'stop' &&
          (!driver ||
              t.phase != 'running' ||
              data['index'] != t.stopIndex + 1 ||
              t.stopIndex + 1 >= t.stops.length)) {
        throw const ApiFailure('سجّل المحطات بالترتيب أثناء الرحلة');
      } else if (kind == 'boarding' && (!driver || t.phase != 'running')) {
        throw const ApiFailure('ابدأ الرحلة قبل تسجيل الركوب');
      } else if (kind == 'attendance' &&
          (driver ||
              t.phase == 'completed' ||
              t.boarding['e01'] == 'boarded')) {
        throw const ApiFailure(
          'لا يمكن تغيير الحضور بعد الركوب أو انتهاء الرحلة',
        );
      } else if (kind == 'rating' && (driver || t.phase != 'completed')) {
        throw const ApiFailure('التقييم بعد انتهاء الرحلة');
      }
    }
    final event = {
      'id':
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}',
      'trip': trip,
      'kind': kind,
      'actor': driver ? 'driver' : 'employee',
      'data': data,
    };
    final previous = jsonEncode(snapshot);
    if (!localDemo) outbox.add(event);
    _apply(event);
    if (localDemo && ['complaint', 'incident', 'rating'].contains(kind)) {
      (snapshot['reports'] as List).insert(0, {
        ...event,
        'status': 'demo',
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    try {
      await _persist();
    } catch (_) {
      outbox.remove(event);
      snapshot = Map<String, dynamic>.from(jsonDecode(previous) as Map);
      rethrow;
    }
    notifyListeners();
    if (!localDemo) unawaited(sync());
  }

  void _apply(Map<String, dynamic> event) {
    final matches = (snapshot['trips'] as List).where(
      (v) => v['id'] == event['trip'],
    );
    if (matches.isEmpty) return;
    final t = matches.first as Map;
    final data = event['data'] as Map;
    switch (event['kind']) {
      case 'phase':
        t['phase'] = data['value'];
        if (data['value'] == 'completed') t['location'] = null;
      case 'attendance':
        (t['attendance'] as Map)['e01'] = data['value'];
      case 'boarding':
        (t['boarding'] as Map)[data['passenger']] = data['value'];
      case 'stop':
        t['stopIndex'] = data['index'];
      case 'tracking':
        t['location'] = null;
      case 'incident':
        if (data['type'] == 'delay') t['delay'] = data['minutes'];
    }
  }

  Future<void> setNotifications(bool value) async {
    await preferences.setBool('notifications', value);
    notifyListeners();
  }

  Future<void> setPickup(String value) async {
    await preferences.setString('pickup', value);
    notifyListeners();
  }

  Future<void> markRead(Iterable<String> ids) async {
    await preferences.setStringList('readNotices', {...read, ...ids}.toList());
    notifyListeners();
  }

  Future<void> setBaseUrl(String value) async {
    final u = Uri.tryParse(value.trim());
    if (u == null ||
        !['http', 'https'].contains(u.scheme) ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.query.isNotEmpty ||
        u.fragment.isNotEmpty) {
      throw const ApiFailure('عنوان الخدمة غير صالح');
    }
    baseUrl = value.trim().replaceFirst(RegExp(r'/+$'), '');
    await preferences.setString('apiBase', baseUrl);
    error = null;
    await sync();
  }

  Future<Map<String, dynamic>> busQr(String busId) async => localDemo
      ? {
          'id': busId,
          'name': 'باص تجريبي خط ٠٤',
          'plate': 'أ ب ج ١٢٣٤',
          'token': 'KNYDEMO.$busId',
        }
      : _decode(await _get('/bus-qr?bus=${Uri.encodeComponent(busId)}'));
  Future<String> selfBoard(String trip, String token) async {
    if (localDemo) {
      final t = trips.where((t) => t.id == trip).firstOrNull;
      if (t == null || t.phase != 'running' || token != 'KNYDEMO.${t.busId}') {
        throw const ApiFailure('ابدأ الرحلة وامسح كود الباص التجريبي الصحيح');
      }
      if (t.boarding['e01'] == 'boarded') {
        return 'ركوبك مسجّل بالفعل في الرحلة دي';
      }
      final previous = jsonEncode(snapshot);
      t.boarding['e01'] = 'boarded';
      t.attendance['e01'] = 'confirmed';
      try {
        await _persist();
      } catch (_) {
        snapshot = Map<String, dynamic>.from(jsonDecode(previous) as Map);
        rethrow;
      }
      notifyListeners();
      return 'تم تسجيل ركوبك في التجربة المحلية';
    }
    final data = _decode(
      await _post('/self-board', {
        'trip': trip,
        'token': token,
        'actor': 'employee',
      }),
    );
    final matches = (snapshot['trips'] as List).where((t) => t['id'] == trip);
    if (matches.isNotEmpty) {
      final t = matches.first as Map;
      (t['boarding'] as Map)['e01'] = 'boarded';
      (t['attendance'] as Map)['e01'] = 'confirmed';
      (t.putIfAbsent('boardedAt', () => <String, dynamic>{}) as Map)['e01'] =
          data['at'];
      (t.putIfAbsent('boardingMethod', () => <String, dynamic>{})
              as Map)['e01'] =
          data['method'];
      await _persist();
      notifyListeners();
    }
    await sync();
    return data['alreadyBoarded'] == true
        ? 'ركوبك مسجّل بالفعل في الرحلة دي'
        : 'تم تسجيل ركوبك بنجاح';
  }

  Future<void> sendLocation(
    String trip,
    double lat,
    double lng,
    double accuracy,
  ) async {
    if (localDemo) return;
    // Never queue old coordinates: a delayed location must not look live.
    _decode(
      await _post('/events', {
        'id': 'loc-${DateTime.now().microsecondsSinceEpoch}',
        'trip': trip,
        'kind': 'location',
        'actor': 'driver',
        'data': {'lat': lat, 'lng': lng, 'accuracy': accuracy},
      }),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    client.close();
    super.dispose();
  }
}
