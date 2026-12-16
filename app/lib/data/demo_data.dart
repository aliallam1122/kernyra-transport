import 'package:timezone/timezone.dart' as tz;

Map<String, dynamic> demoData() {
  final now = tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
  const names = [
    'عمر أحمد',
    'سارة محمد',
    'أحمد علي',
    'منى حسن',
    'يوسف محمود',
    'نور إبراهيم',
    'حسن مصطفى',
    'هبة علي',
    'ريم حسن',
    'كريم محمد',
    'مريم أحمد',
    'زياد محمود',
  ];
  final stops = [
    {'name': 'ميدان دجلة', 'lat': 29.9638, 'lng': 31.2711},
    {'name': 'شارع النصر', 'lat': 29.979, 'lng': 31.279},
    {'name': 'زهراء المعادي', 'lat': 29.9871, 'lng': 31.3061},
    {'name': 'مقر الشركة', 'lat': 30.0266, 'lng': 31.49},
  ];
  final trips = <Map<String, dynamic>>[];
  for (var offset = -3; offset < 7; offset++) {
    for (final night in [false, true]) {
      for (final returning in [false, true]) {
        final date = tz.TZDateTime(
          now.location,
          now.year,
          now.month,
          now.day + offset,
          night ? (returning ? 23 : 17) : (returning ? 17 : 7),
          returning ? 30 : 45,
        );
        final day = date.toIso8601String().substring(0, 10);
        trips.add({
          'id':
              'demo-$day-${night ? 'night' : 'morning'}-${returning ? 'return' : 'out'}',
          'date': day,
          'departure': date.toIso8601String(),
          'returning': returning,
          'shift': night ? 'مسائي' : 'صباحي',
          'line': '٠٤',
          'capacity': 22,
          'busId': 'bus04',
          'phase': offset < 0 ? 'completed' : 'ready',
          'stopIndex': offset < 0 ? 3 : -1,
          'stops': returning ? stops.reversed.toList() : stops,
          'attendance': <String, dynamic>{
            for (var i = 1; i <= 9; i++)
              'e${i.toString().padLeft(2, '0')}': i == 8
                  ? 'absent'
                  : 'confirmed',
          },
          'boarding': <String, dynamic>{
            if (offset < 0)
              for (var i = 1; i <= 7; i++)
                'e${i.toString().padLeft(2, '0')}': 'boarded',
          },
          'delay': offset == -1 ? 10 : 0,
          'location': null,
        });
      }
    }
  }
  return {
    'trips': trips,
    'passengers': [
      for (var i = 0; i < names.length; i++)
        {
          'id': 'e${(i + 1).toString().padLeft(2, '0')}',
          'name': names[i],
          'stop': i ~/ 4,
        },
    ],
    'notices': [
      {
        'id': 'demo-welcome',
        'trip': trips[12]['id'],
        'title': 'أهلًا بيك! دي بيانات تجريبية محفوظة على جهازك',
        'kind': 'attendance',
        'actor': 'employee',
        'at': now.toIso8601String(),
      },
      {
        'id': 'demo-reminder',
        'trip': trips[12]['id'],
        'title': 'جرّب تأكيد حضورك أو ابدأ رحلة من واجهة السائق',
        'kind': 'phase',
        'actor': 'driver',
        'at': now.toIso8601String(),
      },
    ],
    'reports': [
      {
        'id': 'demo-complaint',
        'trip': trips.first['id'],
        'kind': 'complaint',
        'actor': 'employee',
        'data': {
          'category': 'تأخير',
          'details': 'شكوى تجريبية: الباص اتأخر عشر دقايق عن الموعد.',
        },
        'status': 'demo',
        'at': now.toIso8601String(),
      },
      {
        'id': 'demo-rating',
        'trip': trips.first['id'],
        'kind': 'rating',
        'actor': 'employee',
        'data': {'stars': 4},
        'status': 'demo',
        'at': now.toIso8601String(),
      },
      {
        'id': 'demo-delay',
        'trip': trips.first['id'],
        'kind': 'incident',
        'actor': 'driver',
        'data': {
          'type': 'delay',
          'minutes': 10,
          'details': 'بلاغ تجريبي: زحمة عند شارع النصر.',
        },
        'status': 'demo',
        'at': now.toIso8601String(),
      },
    ],
  };
}
