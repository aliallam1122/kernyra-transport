import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/transport_store.dart';
import '../theme.dart';

class LiveRouteMap extends StatelessWidget {
  const LiveRouteMap({
    super.key,
    required this.trip,
    this.height = 250,
    this.loadTiles = true,
  });
  final Trip trip;
  final double height;
  final bool loadTiles;
  @override
  Widget build(BuildContext context) {
    final points = trip.stops
        .map(
          (s) => LatLng(
            (s['lat'] as num).toDouble(),
            (s['lng'] as num).toDouble(),
          ),
        )
        .toList();
    final location = trip.location;
    final age = location == null
        ? null
        : DateTime.now()
              .difference(DateTime.parse(location['at'] as String))
              .inSeconds;
    final fresh =
        age != null && age >= 0 && age <= 60 && trip.phase == 'running';
    final bus = location == null
        ? null
        : LatLng(
            (location['lat'] as num).toDouble(),
            (location['lng'] as num).toDouble(),
          );
    final distance = bus == null
        ? null
        : Geolocator.distanceBetween(
            bus.latitude,
            bus.longitude,
            points.first.latitude,
            points.first.longitude,
          );
    final eta =
        fresh && (location!['accuracy'] as num) <= 100 && distance != null
        ? (distance / (25000 / 60)).ceil().clamp(1, 240)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: height,
            child: FlutterMap(
              key: ValueKey(trip.id),
              options: MapOptions(
                initialCameraFit: CameraFit.bounds(
                  bounds: LatLngBounds.fromPoints(points),
                  padding: const EdgeInsets.all(35),
                ),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                ),
              ),
              children: [
                if (loadTiles)
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.kernyra.kernyra_transportation',
                    maxNativeZoom: 19,
                  ),
                PolylineLayer(
                  polylines: [
                    Polyline(points: points, color: Brand.blue, strokeWidth: 4),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    for (final p in points)
                      Marker(
                        point: p,
                        width: 28,
                        height: 28,
                        child: const Icon(
                          Icons.location_on,
                          color: Brand.blue,
                          size: 28,
                        ),
                      ),
                    if (bus != null)
                      Marker(
                        point: bus,
                        width: 40,
                        height: 40,
                        child: CircleAvatar(
                          backgroundColor: fresh ? Brand.blue : Brand.muted,
                          child: const Icon(
                            Icons.directions_bus,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                  ],
                ),
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution(
                      'OpenStreetMap contributors',
                      onTap: () => launchUrl(
                        Uri.parse('https://www.openstreetmap.org/copyright'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          location == null
              ? 'مفيش موقع مشترك حاليًا'
              : fresh
              ? 'موقع العربية محدث${eta == null ? '' : ' • حوالي $eta دقيقة لأول محطة'}'
              : 'آخر موقع قديم • التتبع غير متصل حاليًا',
          style: const TextStyle(fontSize: 11, color: Brand.muted),
        ),
        const Text(
          'الخط بيربط المحطات للتوضيح؛ مش مسار ملاحي. وقت الوصول تقديري.',
          style: TextStyle(fontSize: 9, color: Brand.muted),
        ),
      ],
    );
  }
}
