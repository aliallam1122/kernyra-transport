import 'package:kernyra_transportation/services/device_services.dart';

Map<String, dynamic> fixture() {
  final day = CairoClock.day(DateTime.now());
  final stops = [
    {'name': 'ميدان دجلة', 'lat': 29.9638, 'lng': 31.2711},
    {'name': 'شارع النصر', 'lat': 29.979, 'lng': 31.279},
    {'name': 'زهراء المعادي', 'lat': 29.9871, 'lng': 31.3061},
    {'name': 'مقر الشركة', 'lat': 30.0266, 'lng': 31.49},
  ];
  return {
    'trips': [
      for (final returning in [false, true])
        {
          'id': '$day-${returning ? 'pm' : 'am'}',
          'date': day,
          'departure': '${day}T${returning ? '17:30' : '07:45'}:00+02:00',
          'returning': returning,
          'shift': 'صباحي',
          'phase': 'ready',
          'stopIndex': -1,
          'delay': 0,
          'stops': returning ? stops.reversed.toList() : stops,
          'attendance': <String, dynamic>{},
          'boarding': <String, dynamic>{},
          'location': null,
          'capacity': 22,
          'line': '٠٤',
        },
    ],
    'passengers': [
      {'id': 'e01', 'name': 'عمر أحمد', 'stop': 0},
      {'id': 'e02', 'name': 'سارة محمد', 'stop': 0},
    ],
    'notices': <dynamic>[],
    'reports': <dynamic>[],
  };
}
