import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data/transport_store.dart';
import 'services/device_services.dart';
import 'screens/boarding.dart';
import 'screens/bus_tracking.dart';
import 'screens/demo_login.dart';
import 'theme.dart';
import 'widgets/live_map.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CairoClock.initialize();
  final store = TransportStore(
    await SharedPreferences.getInstance(),
    localDemo: const bool.fromEnvironment('LOCAL_DEMO'),
  );
  final devices = DeviceServices(store);
  await devices.initialize();
  runApp(KernyraApp(store: store, devices: devices));
  store.start();
}

class KernyraApp extends StatelessWidget {
  const KernyraApp({
    super.key,
    required this.store,
    this.devices,
    this.loadMapTiles = true,
  });
  final TransportStore store;
  final DeviceServices? devices;
  final bool loadMapTiles;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'KERNYRA | نقل الموظفين',
    debugShowCheckedModeBanner: false,
    theme: Brand.theme,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: DemoSessionGate(
      store: store,
      devices: devices,
      loadMapTiles: loadMapTiles,
    ),
  );
}

class DemoSessionGate extends StatefulWidget {
  const DemoSessionGate({
    super.key,
    required this.store,
    this.devices,
    this.loadMapTiles = true,
  });
  final TransportStore store;
  final DeviceServices? devices;
  final bool loadMapTiles;
  @override
  State<DemoSessionGate> createState() => _DemoSessionGateState();
}

class _DemoSessionGateState extends State<DemoSessionGate> {
  String? role;
  @override
  void initState() {
    super.initState();
    final saved = widget.store.preferences.getString('demo.session.role');
    role = ['employee', 'driver'].contains(saved) ? saved : null;
  }

  Future<void> enter(bool driver, bool remember) async {
    final value = driver ? 'driver' : 'employee';
    if (remember) {
      if (!await widget.store.preferences.setString(
        'demo.session.role',
        value,
      )) {
        throw StateError('Could not remember demo role');
      }
    } else {
      await widget.store.preferences.remove('demo.session.role');
    }
    if (mounted) setState(() => role = value);
  }

  Future<void> logout() async {
    await widget.devices?.stopTracking();
    if (!await widget.store.preferences.remove('demo.session.role')) {
      throw StateError('Could not clear demo role');
    }
    if (mounted) setState(() => role = null);
  }

  @override
  Widget build(BuildContext context) => role == null
      ? DemoLoginScreen(onEnter: enter)
      : TransportShell(
          key: ValueKey(role),
          store: widget.store,
          devices: widget.devices,
          loadMapTiles: widget.loadMapTiles,
          initialDriver: role == 'driver',
          onLogout: logout,
        );
}

class TransportShell extends StatefulWidget {
  const TransportShell({
    super.key,
    required this.store,
    this.devices,
    this.loadMapTiles = true,
    this.initialDriver = false,
    this.onLogout,
  });
  final TransportStore store;
  final DeviceServices? devices;
  final bool loadMapTiles;
  final bool initialDriver;
  final Future<void> Function()? onLogout;
  @override
  State<TransportShell> createState() => _TransportShellState();
}

class _TransportShellState extends State<TransportShell> {
  TransportStore get s => widget.store;
  DeviceServices? get d => widget.devices;
  bool driver = false;
  int tab = 0;
  late String date;
  String? tripId;
  bool history = false;
  @override
  void initState() {
    super.initState();
    driver = widget.initialDriver;
    date = CairoClock.day(DateTime.now());
    s.addListener(refresh);
    d?.addListener(refresh);
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    s.removeListener(refresh);
    d?.removeListener(refresh);
    super.dispose();
  }

  List<Trip> get daily => s.trips
      .where((t) => t.date == date && t.json['shift'] == s.shift)
      .toList();
  Trip? get trip {
    final matching = s.trips.where((t) => t.id == tripId);
    if (matching.isNotEmpty) return matching.first;
    final active = daily.where((t) => t.phase == 'running');
    if (active.isNotEmpty) return active.first;
    final next = daily.where((t) => t.phase != 'completed');
    return next.isNotEmpty ? next.first : daily.firstOrNull;
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> attempt(Future<void> Function() fn) async {
    try {
      await fn();
    } catch (e) {
      message(e is ApiFailure ? e.message : 'تعذّر تنفيذ العملية. حاول تاني.');
    }
  }

  Future<bool> ask(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> mutate(Trip t, String kind, Map<String, dynamic> data) async {
    await s.mutate(t.id, kind, data, driver: driver);
    message(
      s.online ? 'تم حفظ العملية' : 'اتحفظت على الجهاز؛ هتتبعت مع رجوع الاتصال',
    );
  }

  Widget title(String text, [String? subtitle]) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (subtitle != null)
          Text(
            subtitle,
            style: const TextStyle(fontSize: 12, color: Brand.muted),
          ),
      ],
    ),
  );
  Widget tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFEEF2FF),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        color: Brand.blue,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
  String phase(Trip t) => switch (t.phase) {
    'running' => 'الرحلة جارية',
    'completed' => 'مكتملة',
    _ => 'لم تبدأ',
  };
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFFEAF0FF),
                      child: Text(
                        driver ? 'م' : 'ع',
                        style: const TextStyle(color: Brand.blue),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        SvgPicture.asset(
                          'assets/brand/symbol.svg',
                          width: 30,
                          height: 30,
                        ),
                        const SizedBox(width: 6),
                        SvgPicture.asset(
                          'assets/brand/logo.svg',
                          width: 108,
                          height: 32,
                        ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'الإشعارات',
                      onPressed: () => setState(() => tab = 2),
                      icon: Badge(
                        isLabelVisible: s.notices.any(
                          (n) => !s.read.contains(n['id']),
                        ),
                        backgroundColor: Brand.cyan,
                        child: const Icon(Icons.notifications_none),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.localDemo
                            ? 'بيانات تجريبية • تجربة محلية على جهازك'
                            : s.syncing
                            ? 'جاري المزامنة…'
                            : s.online
                            ? 'متصل • خدمة التجربة'
                            : 'بدون اتصال • محفوظ على الجهاز',
                        style: TextStyle(
                          fontSize: 10,
                          color: s.online ? Brand.blue : Brand.muted,
                        ),
                      ),
                    ),
                    tag(driver ? 'سائق • تجريبي' : 'موظف • تجريبي'),
                  ],
                ),
              ),
              if (s.outbox.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.outbox.length} عمليات في انتظار المزامنة',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Brand.muted,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: s.syncing ? null : s.sync,
                        child: const Text('مزامنة'),
                      ),
                    ],
                  ),
                ),
              if (s.error != null)
                MaterialBanner(
                  content: Text(s.error!, style: const TextStyle(fontSize: 11)),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() => s.error = null),
                      child: const Text('تمام'),
                    ),
                  ],
                ),
              if (d?.trackingTrip != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.my_location,
                        size: 15,
                        color: Brand.blue,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'مشاركة موقع الرحلة نشطة',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                      TextButton(
                        onPressed: d!.stopTracking,
                        child: const Text('إيقاف'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: s.sync,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      switch (tab) {
                        0 => home(),
                        1 => schedule(),
                        2 => notifications(),
                        _ => account(),
                      },
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (v) => setState(() => tab = v),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          label: 'الرئيسية',
        ),
        NavigationDestination(
          icon: Icon(Icons.directions_bus_outlined),
          label: 'رحلاتي',
        ),
        NavigationDestination(
          icon: Icon(Icons.notifications_none),
          label: 'الإشعارات',
        ),
        NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
      ],
    ),
  );
  Widget home() {
    final t = trip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title(
          'صباح الخير، ${driver ? 'محمد' : 'عمر'} ☀',
          driver
              ? 'طريق السلامة. تابع محطاتك وركابك.'
              : 'مشوارك محسوب، ووقتك ليك.',
        ),
        if (t == null)
          empty()
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${t.date} • ${s.shift}',
                  style: const TextStyle(fontSize: 12, color: Brand.muted),
                ),
              ),
              tag(phase(t)),
            ],
          ),
          const SizedBox(height: 14),
          if (!driver) LiveRouteMap(trip: t, loadTiles: widget.loadMapTiles),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => BusTrackingScreen(
                  store: s,
                  tripId: t.id,
                  loadTiles: widget.loadMapTiles,
                ),
              ),
            ),
            icon: const Icon(Icons.map_outlined),
            label: const Text('فتح خريطة الباص'),
          ),
          const SizedBox(height: 16),
          tripCard(t, full: true),
          if (driver) ...[
            const SizedBox(height: 20),
            stations(t),
            const SizedBox(height: 14),
            driverActions(t),
          ] else ...[
            const SizedBox(height: 14),
            employeeActions(t),
          ],
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () => openDetails(t),
            icon: const Icon(Icons.route_outlined),
            label: const Text('تفاصيل الرحلة والمحطات'),
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'حسابات وخطوط تجريبية • دخول شكلي',
          textAlign: TextAlign.center,
          style: TextStyle(color: Brand.muted, fontSize: 10),
        ),
      ],
    );
  }

  Widget empty() => Surface(
    child: Column(
      children: [
        const Icon(Icons.event_available_outlined, size: 42, color: Brand.blue),
        const SizedBox(height: 12),
        const Text(
          'مفيش رحلة معروضة لليوم ده',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'اختار يوم من الجدول أو اتصل بخدمة التجربة.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Brand.muted),
        ),
        TextButton(
          onPressed: () => setState(() => tab = 1),
          child: const Text('جدول الرحلات'),
        ),
        TextButton(onPressed: s.sync, child: const Text('إعادة المحاولة')),
      ],
    ),
  );
  Widget tripCard(Trip t, {bool full = false}) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                t.returning ? 'رحلة العودة' : 'رحلة الذهاب',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
            tag('خط ٠٤'),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          t.title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: info(
                Icons.schedule,
                CairoClock.time(t.departure),
                'موعد الانطلاق',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: info(
                Icons.location_on_outlined,
                s.employeeStop,
                'نقطة الركوب',
              ),
            ),
          ],
        ),
        if (t.delay > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'تأخير مُبلغ عنه: ${t.delay} دقيقة',
              style: const TextStyle(color: Color(0xFF9C5E00), fontSize: 12),
            ),
          ),
        if (full) ...[
          const SizedBox(height: 14),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(
              backgroundColor: Brand.background,
              child: Icon(Icons.person_outline),
            ),
            title: const Text(
              'محمد عبدالرحمن',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              driver
                  ? '${s.passengers.length} راكب • ${t.boarded} تم ركوبهم'
                  : 'تويوتا كوستر • أ ب ج ١٢٣٤',
              style: const TextStyle(fontSize: 11),
            ),
            trailing: IconButton(
              tooltip: 'اتصال بالسائق',
              onPressed: () => callContact('driverPhone'),
              icon: const Icon(Icons.phone_outlined, color: Brand.blue),
            ),
          ),
          if (driver)
            LiveRouteMap(trip: t, height: 150, loadTiles: widget.loadMapTiles),
        ] else
          Text(
            '${t.date} • ${phase(t)}',
            style: const TextStyle(color: Brand.muted, fontSize: 11),
          ),
      ],
    ),
  );
  Widget info(IconData icon, String value, String label) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Brand.background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 21, color: Brand.blue),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
        Text(label, style: const TextStyle(fontSize: 10, color: Brand.muted)),
      ],
    ),
  );
  Widget employeeActions(Trip t) {
    final attendance = t.attendance['e01'];
    final boarded = t.boarding['e01'] == 'boarded';
    final locked = t.phase == 'completed' || boarded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (boarded)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              '✓ تم تسجيل ركوبك',
              textAlign: TextAlign.center,
              style: TextStyle(color: Brand.blue, fontWeight: FontWeight.bold),
            ),
          ),
        if (boarded && (t.json['boardedAt'] as Map?)?['e01'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '${(t.json['boardingMethod'] as Map?)?['e01'] == 'employee_scan' ? 'تسجيل ذاتي' : 'تسجيل بواسطة السائق'} • ${CairoClock.time(DateTime.parse((t.json['boardedAt'] as Map)['e01'] as String))}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Brand.muted),
            ),
          ),
        if (!locked)
          OutlinedButton.icon(
            onPressed: () => attempt(() async {
              if (attendance == 'confirmed' &&
                  !await ask(
                    'إلغاء الحضور؟',
                    'إلغاء تأكيد حضورك لهذه الرحلة فقط؟',
                  )) {
                return;
              }
              await mutate(t, 'attendance', {
                'value': attendance == 'confirmed' ? 'none' : 'confirmed',
              });
            }),
            icon: Icon(
              attendance == 'confirmed' ? Icons.check_circle : Icons.check,
            ),
            label: Text(
              attendance == 'confirmed' ? 'حضورك مؤكد' : 'تأكيد الحضور للرحلة',
            ),
          ),
        if (!locked)
          FilledButton.icon(
            onPressed: t.phase != 'running'
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => BoardingScanner(store: s, tripId: t.id),
                    ),
                  ),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('مسح كود الباص وتسجيل الركوب'),
          ),
        if (!locked && t.phase != 'running')
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'مسح كود الباص بيتفعّل لما السائق يبدأ الرحلة.',
              style: TextStyle(fontSize: 11, color: Brand.muted),
              textAlign: TextAlign.center,
            ),
          ),
        if (!locked)
          TextButton(
            onPressed: () => attempt(() async {
              if (await ask(
                'مش هتركب النهاردة؟',
                'هيتم تسجيل اعتذارك عن الرحلة المختارة فقط.',
              )) {
                await mutate(t, 'attendance', {'value': 'absent'});
              }
            }),
            child: Text(
              attendance == 'absent' ? 'اعتذرت عن الرحلة' : 'مش هركب النهاردة',
            ),
          ),
        if (t.phase == 'completed')
          OutlinedButton.icon(
            onPressed: () => rating(t),
            icon: const Icon(Icons.star_outline),
            label: const Text('تقييم الرحلة'),
          ),
        TextButton.icon(
          onPressed: () => report(t, incident: false),
          icon: const Icon(Icons.chat_bubble_outline, size: 18),
          label: const Text('شكوى أو ملاحظة'),
        ),
      ],
    );
  }

  Widget stations(Trip t) => Surface(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Text(
            'محطات الرحلة',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        for (var i = 0; i < t.stops.length; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: i <= t.stopIndex
                  ? Brand.blue
                  : const Color(0xFFEEF2FF),
              child: Icon(
                i <= t.stopIndex ? Icons.check : Icons.location_on_outlined,
                size: 18,
                color: i <= t.stopIndex ? Colors.white : Brand.blue,
              ),
            ),
            title: Text(
              t.stops[i]['name'] as String,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              i <= t.stopIndex
                  ? 'تم الوصول'
                  : i == t.stopIndex + 1
                  ? 'المحطة التالية'
                  : 'لاحقًا',
              style: const TextStyle(fontSize: 10, color: Brand.muted),
            ),
            trailing: driver && t.phase == 'running' && i == t.stopIndex + 1
                ? TextButton(
                    onPressed: () =>
                        attempt(() => mutate(t, 'stop', {'index': i})),
                    child: const Text('وصلت'),
                  )
                : null,
          ),
      ],
    ),
  );
  Widget driverActions(Trip t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        onPressed: t.phase == 'completed'
            ? null
            : () => attempt(() async {
                final finish = t.phase == 'running';
                if (finish && t.stopIndex < t.stops.length - 1) {
                  message('سجّل الوصول للمحطة الأخيرة قبل إنهاء الرحلة');
                  return;
                }
                if (!await ask(
                  finish ? 'إنهاء الرحلة؟' : 'جاهز للانطلاق؟',
                  finish
                      ? 'هتتوقف مشاركة الموقع ويتم حفظ سجل الرحلة.'
                      : 'هتبدأ الرحلة. مشاركة الموقع بتتفعّل من الزر المخصص.',
                )) {
                  return;
                }
                await mutate(t, 'phase', {
                  'value': finish ? 'completed' : 'running',
                });
                if (finish) await d?.stopTracking();
              }),
        icon: Icon(
          t.phase == 'running' ? Icons.stop_circle_outlined : Icons.play_arrow,
        ),
        label: Text(
          t.phase == 'completed'
              ? 'اكتملت الرحلة'
              : t.phase == 'running'
              ? 'إنهاء الرحلة'
              : 'بدء الرحلة',
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => passengers(t.id),
        icon: const Icon(Icons.groups_outlined),
        label: Text('قائمة الركاب • ${t.boarded} / ${s.passengers.length}'),
      ),
      OutlinedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => BusCode(store: s, busId: t.busId),
          ),
        ),
        icon: const Icon(Icons.qr_code),
        label: const Text('عرض كود الباص'),
      ),
      if (t.phase == 'running') ...[
        OutlinedButton.icon(
          onPressed: d == null
              ? null
              : () => attempt(() async {
                  if (d!.trackingTrip == t.id) {
                    await d!.stopTracking();
                  } else {
                    await d!.startTracking(t);
                  }
                }),
          icon: const Icon(Icons.my_location),
          label: Text(
            d?.trackingTrip == t.id
                ? 'إيقاف مشاركة الموقع'
                : 'مشاركة موقعي أثناء الرحلة',
          ),
        ),
        if (d?.error != null)
          Text(
            d!.error!,
            style: const TextStyle(fontSize: 11, color: Brand.muted),
          ),
        OutlinedButton.icon(
          onPressed: d == null
              ? null
              : () => attempt(
                  () => d!.directions(
                    t.stops[(t.stopIndex + 1).clamp(0, t.stops.length - 1)],
                  ),
                ),
          icon: const Icon(Icons.navigation_outlined),
          label: const Text('الاتجاهات للمحطة التالية'),
        ),
      ],
      if (t.phase != 'completed')
        TextButton.icon(
          onPressed: () => report(t, incident: true),
          icon: const Icon(Icons.warning_amber_rounded),
          label: const Text('الإبلاغ عن تأخير أو عطل'),
        ),
      if (t.phase == 'completed')
        OutlinedButton.icon(
          onPressed: () => summary(t),
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('ملخص الرحلة'),
        ),
    ],
  );
  void passengers(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (c) => ListenableBuilder(
        listenable: s,
        builder: (c, _) {
          final t = s.trips.firstWhere((t) => t.id == id);
          return Scaffold(
            appBar: AppBar(title: const Text('ركاب الرحلة')),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                title(
                  '${t.boarded} تم ركوبهم من ${s.passengers.length}',
                  'سجّل الركوب عند الوقوف • الحالة محفوظة لكل رحلة',
                ),
                for (final p in s.passengers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            p['name'] as String,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${t.returning ? 'مقر الشركة' : t.stops[p['stop'] as int]['name']} • ${(t.json['boardingMethod'] as Map?)?[p['id']] == 'employee_scan'
                                ? 'سجّل ركوبه ذاتيًا'
                                : t.attendance[p['id']] == 'absent'
                                ? 'معتذر'
                                : 'متوقع الركوب'}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Brand.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            initialValue:
                                t.boarding[p['id']] as String? ?? 'pending',
                            decoration: const InputDecoration(
                              labelText: 'حالة الراكب',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'pending',
                                child: Text('لم يركب بعد'),
                              ),
                              DropdownMenuItem(
                                value: 'boarded',
                                child: Text('ركب'),
                              ),
                              DropdownMenuItem(
                                value: 'absent',
                                child: Text('غائب'),
                              ),
                            ],
                            onChanged: t.phase != 'running'
                                ? null
                                : (v) => attempt(
                                    () => s.mutate(t.id, 'boarding', {
                                      'passenger': p['id'],
                                      'value': v,
                                    }, driver: true),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
  Widget schedule() {
    final today = CairoClock.now();
    final days = List.generate(
      7,
      (i) => CairoClock.day(today.add(Duration(days: i))),
    );
    final entries = s.trips
        .where(
          (t) =>
              t.json['shift'] == s.shift &&
              (history ? t.phase == 'completed' : t.date == date),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title('رحلاتي', 'اختار اليوم والوردية لمتابعة رحلاتك'),
        DropdownButtonFormField<String>(
          initialValue: s.shift,
          decoration: const InputDecoration(labelText: 'الوردية'),
          items: const [
            DropdownMenuItem(value: 'صباحي', child: Text('وردية صباحية')),
            DropdownMenuItem(value: 'مسائي', child: Text('وردية مسائية')),
          ],
          onChanged: (v) => attempt(() async {
            await s.preferences.setString('shift', v!);
            setState(() => tripId = null);
          }),
        ),
        const SizedBox(height: 15),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: days
                .map(
                  (day) => Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: ChoiceChip(
                      label: Text(day.substring(5)),
                      selected: date == day && !history,
                      onSelected: (_) => setState(() {
                        date = day;
                        tripId = null;
                        history = false;
                      }),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilterChip(
              label: const Text('سجل الرحلات المكتملة'),
              selected: history,
              onSelected: (v) => setState(() => history = v),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'تحديث',
              onPressed: s.sync,
              icon: const Icon(Icons.sync),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (entries.isEmpty) empty(),
        for (final t in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              children: [
                tripCard(t),
                TextButton(
                  onPressed: () {
                    setState(() {
                      tripId = t.id;
                      date = t.date;
                      tab = 0;
                    });
                  },
                  child: const Text('عرض الرحلة'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void openDetails(Trip t) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (c) => Scaffold(
        appBar: AppBar(title: const Text('تفاصيل الرحلة')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            LiveRouteMap(trip: t, loadTiles: widget.loadMapTiles),
            const SizedBox(height: 16),
            tripCard(t),
            const SizedBox(height: 16),
            stations(t),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => callContact('dispatcherPhone'),
              icon: const Icon(Icons.phone_outlined),
              label: const Text('الاتصال بمسؤول الحركة'),
            ),
            const Text(
              'نقاط وخطوط مُعدّة للتجربة • اتبع تعليمات مسؤول الحركة',
              style: TextStyle(fontSize: 11, color: Brand.muted),
            ),
          ],
        ),
      ),
    ),
  );
  Widget notifications() {
    final notices = s.notices
        .where(
          (n) =>
              driver ||
              !(n['kind'] == 'complaint' || n['kind'] == 'rating') ||
              n['actor'] == 'employee',
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title('الإشعارات', 'تحديثات الرحلات • اسحب لتحديث البيانات'),
        if (notices.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  s.markRead(notices.map((n) => n['id'] as String)),
              child: const Text('تحديد الكل كمقروء'),
            ),
          ),
        if (notices.isEmpty)
          const Surface(
            child: Text('مفيش إشعارات جديدة. هتظهر هنا تحديثات رحلاتك.'),
          ),
        for (final n in notices)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Surface(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.read.contains(n['id'])
                      ? Icons.notifications_none
                      : Icons.notifications_active_outlined,
                  color: Brand.blue,
                ),
                title: Text(
                  n['title'] as String,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  '${n['trip']}\n${CairoClock.time(DateTime.parse(n['at'] as String))}',
                  style: const TextStyle(fontSize: 10),
                ),
                onTap: () => attempt(() async {
                  await s.markRead([n['id'] as String]);
                  setState(() {
                    tripId = n['trip'] as String;
                    tab = 0;
                  });
                }),
              ),
            ),
          ),
      ],
    );
  }

  Widget account() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      title('حسابي', 'إعداداتك محفوظة على الجهاز'),
      Surface(
        child: Column(
          children: [
            const CircleAvatar(
              radius: 30,
              backgroundColor: Brand.background,
              child: Icon(Icons.person_outline, color: Brand.blue, size: 32),
            ),
            const SizedBox(height: 10),
            Text(
              driver ? 'محمد عبدالرحمن' : 'عمر أحمد',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              driver ? 'سائق • خط ٠٤' : 'شركة نواة • مقعد ٠٨',
              style: const TextStyle(fontSize: 12, color: Brand.muted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Surface(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('تنبيه قرب الوصول'),
              subtitle: Text(s.employeeStop),
              onTap: pickup,
            ),
            SwitchListTile(
              title: const Text('تنبيهات الجهاز'),
              subtitle: const Text(
                'تذكير محلي قبل الرحلة بـ٥ دقايق',
                style: TextStyle(fontSize: 11),
              ),
              value: s.notifications,
              onChanged: (v) => attempt(() async {
                if (d == null) {
                  throw const ApiFailure('تنبيهات الجهاز غير متاحة هنا');
                }
                final ok = await d!.enableNotifications(v);
                if (v && !ok) {
                  message('فعّل صلاحية التنبيهات من إعدادات الجهاز');
                }
              }),
            ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: Text(driver ? 'بلاغاتي' : 'شكاواي وتقييماتي'),
              trailing: const Icon(Icons.chevron_left),
              onTap: reports,
            ),
            ListTile(
              leading: const Icon(Icons.support_agent),
              title: const Text('التواصل وأرقام الدعم'),
              onTap: contacts,
            ),
            ListTile(
              leading: const Icon(Icons.settings_input_component),
              title: const Text('اتصال خدمة التجربة'),
              subtitle: Text(s.online ? 'متصل' : 'غير متصل'),
              onTap: configure,
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('إعدادات الصلاحيات'),
              onTap: Geolocator.openAppSettings,
            ),
          ],
        ),
      ),
      if (widget.onLogout != null) ...[
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => attempt(() async {
            if (await ask(
              'تسجيل الخروج؟',
              'هترجع لشاشة الدخول التجريبي وهتتوقف مشاركة الموقع لو شغالة.',
            )) {
              await widget.onLogout!();
            }
          }),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('تسجيل الخروج'),
        ),
      ],
      const SizedBox(height: 16),
      const Text(
        'تسجيل دخول تجريبي • بيانات نموذجية\nالموقع مشترك فقط عند تفعيله أثناء الرحلة.\nالتنبيهات البعيدة أثناء إغلاق التطبيق تحتاج ربط Push.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: Brand.muted),
      ),
    ],
  );
  Future<void> pickup() async {
    final value = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('نقطة تنبيه الوصول'),
        children: ['ميدان دجلة', 'شارع النصر', 'زهراء المعادي']
            .map(
              (name) => SimpleDialogOption(
                onPressed: () => Navigator.pop(c, name),
                child: Text(name),
              ),
            )
            .toList(),
      ),
    );
    if (value != null) await attempt(() => s.setPickup(value));
  }

  Future<void> configure() async {
    final input = TextEditingController(text: s.baseUrl);
    final route = DialogRoute<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('خدمة التجربة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'الخدمة المحلية تربط الحضور والموقع بين الواجهات. من المحاكي استخدم 10.0.2.2:8787.',
              style: TextStyle(fontSize: 12),
            ),
            TextField(
              controller: input,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'عنوان API'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, input.text),
            child: const Text('حفظ واتصال'),
          ),
        ],
      ),
    );
    final value = await Navigator.of(context).push(route);
    await route.completed;
    if (value != null) await attempt(() => s.setBaseUrl(value));
    input.dispose();
  }

  Future<void> contacts() async {
    final driverInput = TextEditingController(
      text: s.preferences.getString('driverPhone') ?? '',
    );
    final dispatch = TextEditingController(
      text: s.preferences.getString('dispatcherPhone') ?? '',
    );
    final route = DialogRoute<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('أرقام التواصل'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'أدخل أرقام التشغيل الفعلية. لا توجد أرقام افتراضية.',
              style: TextStyle(fontSize: 12),
            ),
            TextField(
              controller: driverInput,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم السائق'),
            ),
            TextField(
              controller: dispatch,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم مسؤول الحركة'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () async {
              final valid = RegExp(r'^\+?[0-9]{7,15}$');
              if ([
                driverInput.text,
                dispatch.text,
              ].any((v) => v.isNotEmpty && !valid.hasMatch(v))) {
                message('أدخل رقمًا صحيحًا من ٧ إلى ١٥ رقم');
                return;
              }
              await s.preferences.setString('driverPhone', driverInput.text);
              await s.preferences.setString('dispatcherPhone', dispatch.text);
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    await Navigator.of(context).push(route);
    await route.completed;
    driverInput.dispose();
    dispatch.dispose();
  }

  Future<void> callContact(String key) async {
    final phone = s.preferences.getString(key);
    if (phone == null || phone.isEmpty) {
      await contacts();
      return;
    }
    await attempt(() async {
      if (!await launchUrl(Uri(scheme: 'tel', path: phone))) {
        throw const ApiFailure('مفيش تطبيق اتصال متاح على الجهاز');
      }
    });
  }

  Future<void> report(Trip t, {required bool incident}) async {
    final form = GlobalKey<FormState>();
    String category = incident ? 'delay' : 'تأخير';
    final details = TextEditingController();
    final minutes = TextEditingController(text: '10');
    bool sending = false;
    final route = ModalBottomSheetRoute<void>(
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.viewInsetsOf(c).bottom + 24,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title(
                      incident ? 'الإبلاغ عن مشكلة' : 'شكوى أو ملاحظة',
                      'البلاغ هيتحفظ ويظهر في سجل المتابعة',
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(labelText: 'النوع'),
                      items:
                          (incident
                                  ? ['delay', 'breakdown']
                                  : [
                                      'تأخير',
                                      'سلوك السائق',
                                      'نقطة الركوب',
                                      'حالة العربية',
                                      'أخرى',
                                    ])
                              .map(
                                (v) => DropdownMenuItem(
                                  value: v,
                                  child: Text(
                                    v == 'delay'
                                        ? 'تأخير'
                                        : v == 'breakdown'
                                        ? 'عطل بالعربية'
                                        : v,
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => update(() => category = v!),
                    ),
                    if (incident && category == 'delay')
                      TextFormField(
                        controller: minutes,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'التأخير بالدقائق',
                        ),
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          return n == null || n < 1 || n > 180
                              ? 'من ١ إلى ١٨٠ دقيقة'
                              : null;
                        },
                      ),
                    TextFormField(
                      controller: details,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: 1500,
                      decoration: const InputDecoration(labelText: 'التفاصيل'),
                      validator: (v) => (v ?? '').trim().length < 5
                          ? 'اكتب تفاصيل لا تقل عن ٥ حروف'
                          : null,
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: sending
                          ? null
                          : () async {
                              if (!form.currentState!.validate()) return;
                              update(() => sending = true);
                              try {
                                await s.mutate(
                                  t.id,
                                  incident ? 'incident' : 'complaint',
                                  incident
                                      ? {
                                          'type': category,
                                          'details': details.text.trim(),
                                          if (category == 'delay')
                                            'minutes': int.parse(minutes.text),
                                        }
                                      : {
                                          'category': category,
                                          'details': details.text.trim(),
                                        },
                                  driver: driver,
                                );
                                if (c.mounted) Navigator.pop(c);
                                message(
                                  'البلاغ محفوظ؛ حالة الإرسال موجودة في السجل',
                                );
                              } catch (_) {
                                message('تعذّر حفظ البلاغ. حاول تاني.');
                                if (c.mounted) update(() => sending = false);
                              }
                            },
                      child: Text(sending ? 'جاري الحفظ…' : 'حفظ البلاغ'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await Navigator.of(context).push(route);
    await route.completed;
    details.dispose();
    minutes.dispose();
  }

  void reports() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (c) => ListenableBuilder(
        listenable: s,
        builder: (c, _) {
          final remote = s.reports
              .where((r) => r['actor'] == (driver ? 'driver' : 'employee'))
              .toList();
          final pending = s.outbox
              .where(
                (r) =>
                    ['complaint', 'incident', 'rating'].contains(r['kind']) &&
                    r['actor'] == (driver ? 'driver' : 'employee'),
              )
              .toList();
          return Scaffold(
            appBar: AppBar(
              title: Text(driver ? 'بلاغاتي' : 'شكاواي وتقييماتي'),
            ),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (remote.isEmpty && pending.isEmpty)
                  const Surface(child: Text('لسه مفيش بلاغات أو تقييمات.')),
                for (final r in [...pending, ...remote])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['kind'] == 'rating'
                                ? 'تقييم الرحلة'
                                : r['kind'] == 'incident'
                                ? 'بلاغ رحلة'
                                : 'شكوى',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            (r['data'] as Map)['details']?.toString() ??
                                '${(r['data'] as Map)['stars']} / ٥',
                          ),
                          const SizedBox(height: 8),
                          tag(
                            r['status'] == 'demo'
                                ? 'تجريبي • محفوظ على جهازك'
                                : r['status'] == 'received'
                                ? 'تم الاستلام • قيد المتابعة'
                                : 'محفوظ • في انتظار الإرسال',
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
  Future<void> rating(Trip t) async {
    int stars = 5;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('تقييم الرحلة'),
          content: Wrap(
            children: List.generate(
              5,
              (i) => IconButton(
                tooltip: '${i + 1} نجوم',
                onPressed: () => update(() => stars = i + 1),
                icon: Icon(
                  i < stars ? Icons.star : Icons.star_border,
                  color: Brand.blue,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('رجوع'),
            ),
            TextButton(
              onPressed: () => attempt(() async {
                await s.mutate(t.id, 'rating', {'stars': stars}, driver: false);
                if (c.mounted) Navigator.pop(c);
              }),
              child: const Text('حفظ التقييم'),
            ),
          ],
        ),
      ),
    );
  }

  void summary(Trip t) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('ملخص الرحلة'),
      content: Text(
        '${t.title}\n${t.date}\nركب: ${t.boarded}\nغائب: ${t.boarding.values.where((v) => v == 'absent').length}\nبدون تسجيل: ${s.passengers.length - t.boarding.values.where((v) => v != 'pending').length}\nالتأخير: ${t.delay} دقيقة',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('تمام'),
        ),
      ],
    ),
  );
}
