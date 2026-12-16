import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/transport_store.dart';
import '../services/device_services.dart';
import '../theme.dart';

/// Real geographic tiles and a live fix from the trip API. The optional preview
/// is local-only: it never publishes synthetic GPS coordinates to the backend.
class BusTrackingScreen extends StatefulWidget {
  const BusTrackingScreen({
    super.key,
    required this.store,
    required this.tripId,
    this.loadTiles = true,
  });
  final TransportStore store;
  final String tripId;
  final bool loadTiles;
  @override
  State<BusTrackingScreen> createState() => _BusTrackingScreenState();
}

class _BusTrackingScreenState extends State<BusTrackingScreen> {
  final controller = MapController();
  Timer? timer;
  bool ready = false, following = true, demo = false, tileError = false;
  int step = 0, tileVersion = 0;
  String? lastFix;
  Trip? get trip =>
      widget.store.trips.where((t) => t.id == widget.tripId).firstOrNull;
  List<LatLng> get points =>
      trip?.stops
          .map(
            (s) => LatLng(
              (s['lat'] as num).toDouble(),
              (s['lng'] as num).toDouble(),
            ),
          )
          .toList() ??
      [];
  LatLng? get realBus {
    final l = trip?.location;
    return l == null
        ? null
        : LatLng((l['lat'] as num).toDouble(), (l['lng'] as num).toDouble());
  }

  LatLng? get bus {
    if (!demo) return realBus;
    final route = points;
    if (route.length < 2) return route.firstOrNull;
    final progress = (step % 90) / 90 * (route.length - 1);
    final i = progress.floor().clamp(0, route.length - 2);
    final fraction = progress - i;
    return LatLng(
      route[i].latitude +
          (route[i + 1].latitude - route[i].latitude) * fraction,
      route[i].longitude +
          (route[i + 1].longitude - route[i].longitude) * fraction,
    );
  }

  int? get age {
    final at = trip?.location?['at'];
    return at is String
        ? DateTime.now().difference(DateTime.parse(at)).inSeconds
        : null;
  }

  bool get fresh =>
      !demo &&
      trip?.phase == 'running' &&
      widget.store.online &&
      age != null &&
      age! >= 0 &&
      age! <= 60;
  @override
  void initState() {
    super.initState();
    widget.store.addListener(update);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => step++);
      if (demo && following) centerOnBus();
    });
  }

  void update() {
    if (!mounted) return;
    final fix = trip?.location?['at'] as String?;
    setState(() {});
    if (ready && following && !demo && fresh && fix != lastFix) {
      lastFix = fix;
      centerOnBus();
    }
  }

  void centerOnBus() {
    final p = bus;
    if (ready && p != null) {
      controller.move(p, math.max(controller.camera.zoom, 14));
    }
  }

  void fitRoute() {
    if (ready && points.length >= 2) {
      controller.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([...points, ?bus]),
          padding: const EdgeInsets.fromLTRB(40, 75, 40, 90),
        ),
      );
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    widget.store.removeListener(update);
    controller.dispose();
    super.dispose();
  }

  Future<void> externalMap() async {
    final p = bus;
    if (p == null) return;
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${p.latitude},${p.longitude}',
    });
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('No map app');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح تطبيق الخرائط')),
        );
      }
    }
  }

  void showStop(Map<String, dynamic> stop) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              stop['name'] as String,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'نقطة من خط الرحلة',
              style: TextStyle(color: Brand.muted),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('تمام'),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final t = trip;
    if (t == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('خريطة الباص')),
        body: const Center(
          child: Text('الرحلة غير متاحة. ارجع وحدّث جدول الرحلات.'),
        ),
      );
    }
    final p = bus;
    final status = demo
        ? 'عرض تجريبي لحركة الباص'
        : fresh
        ? 'موقع الباص مباشر'
        : realBus != null
        ? 'آخر موقع مسجل للباص'
        : 'في انتظار موقع الباص';
    final color = demo
        ? const Color(0xFF9C5E00)
        : fresh
        ? Brand.blue
        : Brand.muted;
    return Scaffold(
      appBar: AppBar(
        title: const Text('خريطة الباص'),
        actions: [
          IconButton(
            tooltip: 'تحديث موقع الباص',
            onPressed: widget.store.syncing ? null : widget.store.sync,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                const Icon(Icons.directions_bus, color: Brand.blue),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'خط ٠٤ • ${t.date} • ${CairoClock.time(t.departure)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Brand.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${t.boarded} راكب',
                    style: const TextStyle(color: Brand.blue, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: controller,
                  options: MapOptions(
                    initialCameraFit: CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(points),
                      padding: const EdgeInsets.all(55),
                    ),
                    onMapReady: () {
                      ready = true;
                      if (p != null) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) centerOnBus();
                        });
                      }
                    },
                    onPositionChanged: (_, hasGesture) {
                      if (hasGesture && following) {
                        setState(() => following = false);
                      }
                    },
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                  ),
                  children: [
                    if (widget.loadTiles)
                      TileLayer(
                        key: ValueKey(tileVersion),
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName:
                            'com.kernyra.kernyra_transportation',
                        maxNativeZoom: 19,
                        errorTileCallback: (_, _, _) {
                          if (!tileError && mounted) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) setState(() => tileError = true);
                            });
                          }
                        },
                      ),
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: points,
                          color: Brand.blue.withValues(alpha: .6),
                          strokeWidth: 4,
                        ),
                      ],
                    ),
                    if (!demo && p != null && fresh)
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: p,
                            radius: math.min(
                              (t.location!['accuracy'] as num).toDouble(),
                              500,
                            ),
                            useRadiusInMeter: true,
                            color: Brand.blue.withValues(alpha: .12),
                            borderColor: Brand.blue.withValues(alpha: .3),
                            borderStrokeWidth: 1,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        for (var i = 0; i < t.stops.length; i++)
                          Marker(
                            point: points[i],
                            width: 34,
                            height: 34,
                            child: Semantics(
                              label: t.stops[i]['name'] as String,
                              button: true,
                              child: GestureDetector(
                                onTap: () => showStop(t.stops[i]),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Brand.blue,
                                      width: 2,
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '${i + 1}',
                                      style: const TextStyle(
                                        color: Brand.blue,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (p != null)
                          Marker(
                            point: p,
                            width: 56,
                            height: 56,
                            child: Semantics(
                              label: demo
                                  ? 'باص تجريبي'
                                  : fresh
                                  ? 'موقع الباص الحالي'
                                  : 'آخر مكان للباص',
                              child: Container(
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 4,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: color.withValues(alpha: .2),
                                      blurRadius: 16,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.directions_bus_rounded,
                                  color: Colors.white,
                                  size: 29,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  top: 12,
                  left: 14,
                  right: 14,
                  child: Surface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          demo
                              ? Icons.science_outlined
                              : fresh
                              ? Icons.sensors
                              : Icons.sensors_off,
                          color: color,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            status,
                            key: const Key('tracking-status'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          ),
                        ),
                        if (!widget.store.online && !demo)
                          const Text(
                            'بدون اتصال',
                            style: TextStyle(fontSize: 10, color: Brand.muted),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  bottom: 42,
                  child: Column(
                    children: [
                      control(
                        'تكبير الخريطة',
                        Icons.add,
                        () => controller.move(
                          controller.camera.center,
                          (controller.camera.zoom + 1).clamp(3, 19),
                        ),
                      ),
                      const SizedBox(height: 8),
                      control(
                        'تصغير الخريطة',
                        Icons.remove,
                        () => controller.move(
                          controller.camera.center,
                          (controller.camera.zoom - 1).clamp(3, 19),
                        ),
                      ),
                      const SizedBox(height: 8),
                      control('عرض الخط بالكامل', Icons.route, () {
                        setState(() => following = false);
                        fitRoute();
                      }),
                      const SizedBox(height: 8),
                      control(
                        'الرجوع لموقع الباص',
                        Icons.my_location,
                        p == null
                            ? null
                            : () {
                                setState(() => following = true);
                                centerOnBus();
                              },
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  left: 0,
                  child: Container(
                    color: Colors.white.withValues(alpha: .94),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'الخط يربط المحطات للتوضيح',
                            style: TextStyle(fontSize: 9, color: Brand.muted),
                          ),
                        ),
                        InkWell(
                          onTap: () => launchUrl(
                            Uri.parse(
                              'https://www.openstreetmap.org/copyright',
                            ),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Text(
                              '© OpenStreetMap',
                              style: TextStyle(fontSize: 10, color: Brand.blue),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (tileError)
                  Positioned(
                    top: 78,
                    left: 14,
                    right: 14,
                    child: Surface(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'تعذّر تحميل بعض أجزاء الخريطة. راجع الإنترنت.',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              tileError = false;
                              tileVersion++;
                            }),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (demo)
                    const Text(
                      'حركة توضيحية على الخريطة • لا تُرسل كبيانات موقع حقيقية',
                      style: TextStyle(color: Color(0xFF9C5E00), fontSize: 11),
                    )
                  else if (realBus == null)
                    Text(
                      t.phase == 'completed'
                          ? 'انتهت الرحلة وتوقفت مشاركة الموقع.'
                          : 'السائق محتاج يبدأ الرحلة ويفعّل مشاركة الموقع عشان يظهر هنا.',
                      style: const TextStyle(fontSize: 12, color: Brand.muted),
                    )
                  else
                    Text(
                      'آخر تحديث: ${CairoClock.time(DateTime.parse(t.location!['at'] as String))} • ${age == null
                          ? ''
                          : age! < 0
                          ? 'وقت الجهاز غير متوافق'
                          : 'منذ $age ثانية'}${fresh ? '' : ' • الموقع غير مباشر حاليًا'}',
                      style: const TextStyle(fontSize: 11, color: Brand.muted),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'عرض تجريبي',
                            style: TextStyle(fontSize: 13),
                          ),
                          value: demo,
                          onChanged: (v) {
                            setState(() {
                              demo = v;
                              step = 0;
                              following = true;
                            });
                            if (v) {
                              centerOnBus();
                            } else if (realBus != null) {
                              centerOnBus();
                            } else {
                              fitRoute();
                            }
                          },
                        ),
                      ),
                      TextButton.icon(
                        onPressed: p == null ? null : externalMap,
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: Text(
                          demo ? 'فتح مكان التجربة' : 'فتح مكان الباص',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget control(String tooltip, IconData icon, VoidCallback? onPressed) =>
      Material(
        color: Colors.white,
        elevation: 2,
        borderRadius: BorderRadius.circular(12),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, color: onPressed == null ? Brand.muted : Brand.blue),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        ),
      );
}
