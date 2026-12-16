import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:geolocator/geolocator.dart';

import '../data/transport_store.dart';
import '../theme.dart';

class BusCode extends StatefulWidget {
  const BusCode({super.key, required this.store, required this.busId});
  final TransportStore store;
  final String busId;
  @override
  State<BusCode> createState() => _BusCodeState();
}

class _BusCodeState extends State<BusCode> {
  late Future<Map<String, dynamic>> code;
  @override
  void initState() {
    super.initState();
    code = widget.store.busQr(widget.busId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('كود الباص')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'كود ثابت يتعلّق داخل الباص',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        const Text(
          'الموظف بيمسح الكود من حسابه أثناء الرحلة الجارية. مفيش حاجة يمسحها السائق.',
        ),
        const SizedBox(height: 20),
        FutureBuilder<Map<String, dynamic>>(
          future: code,
          builder: (c, s) {
            if (s.hasError) {
              return Surface(
                child: Column(
                  children: [
                    const Text('تعذّر تحميل كود الباص. راجع اتصال الخدمة.'),
                    TextButton(
                      onPressed: () => setState(
                        () => code = widget.store.busQr(widget.busId),
                      ),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return Column(
              children: [
                Text(
                  s.data!['name'] as String,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(s.data!['plate'] as String),
                const SizedBox(height: 16),
                Surface(
                  child: QrImageView(
                    data: s.data!['token'] as String,
                    size: 250,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'افتح KERNYRA ← امسح كود الباص ← يتسجّل ركوبك',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'الكود للباص، مش لموظف بعينه. مفيش بيانات موظفين جواه.',
                  style: TextStyle(fontSize: 12, color: Brand.muted),
                  textAlign: TextAlign.center,
                ),
                ExpansionTile(
                  title: const Text(
                    'نسخ الكود بدل الكاميرا',
                    style: TextStyle(fontSize: 12),
                  ),
                  children: [
                    SelectableText(
                      s.data!['token'] as String,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class BoardingScanner extends StatefulWidget {
  const BoardingScanner({super.key, required this.store, required this.tripId});
  final TransportStore store;
  final String tripId;
  @override
  State<BoardingScanner> createState() => _BoardingScannerState();
}

class _BoardingScannerState extends State<BoardingScanner>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !success) {
      controller.start();
    } else if (state == AppLifecycleState.inactive) {
      controller.stop();
    }
  }

  bool busy = false;
  bool success = false;
  String? result;
  final input = TextEditingController();
  final controller = MobileScannerController(
    formats: [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> scan(String token) async {
    if (busy || success) return;
    setState(() => busy = true);
    try {
      final message = await widget.store.selfBoard(widget.tripId, token.trim());
      if (!mounted) return;
      try {
        await controller.stop();
      } catch (_) {
        /* Boarding already succeeded. */
      }
      if (!mounted) return;
      setState(() {
        result = message;
        success = true;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => result = e is ApiFailure
              ? e.message
              : 'تعذّر التحقق من الرمز. راجع الاتصال بالخدمة.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('مسح كود الباص')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'امسح الكود المعلّق داخل الباص',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 280,
            child: MobileScanner(
              controller: controller,
              onDetect: (capture) {
                final token = capture.barcodes.firstOrNull?.rawValue;
                if (token != null) scan(token);
              },
              errorBuilder: (c, error) => Surface(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.no_photography_outlined,
                      size: 40,
                      color: Brand.muted,
                    ),
                    const Text(
                      'الكاميرا غير متاحة أو الصلاحية مرفوضة',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: Geolocator.openAppSettings,
                      child: const Text('إعدادات الصلاحيات'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (busy) const LinearProgressIndicator(),
        if (result != null)
          Surface(
            child: Text(
              result!,
              textAlign: TextAlign.center,
              style: TextStyle(color: success ? Brand.blue : Brand.ink),
            ),
          ),
        if (success)
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('رجوع للرحلة'),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: input,
          decoration: const InputDecoration(
            labelText: 'أو الصق كود الباص المنسوخ',
          ),
          textDirection: TextDirection.ltr,
          maxLines: 3,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy || success ? null : () => scan(input.text),
          child: const Text('تسجيل ركوبي'),
        ),
        const SizedBox(height: 12),
        const Text(
          'التسجيل الذاتي يحتاج اتصال للتأكد من الباص والرحلة. لو مفيش اتصال اطلب من السائق يسجّلك يدويًا.',
          style: TextStyle(fontSize: 11, color: Brand.muted),
        ),
      ],
    ),
  );
}
