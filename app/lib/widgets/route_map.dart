import 'package:flutter/material.dart';

import '../theme.dart';

/// Deliberately illustrative: no GPS or live map service is connected.
class RouteMap extends StatelessWidget {
  const RouteMap({super.key, this.height = 260, this.compact = false});
  final double height;
  final bool compact;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _MapPainter())),
          if (!compact)
            Positioned(
              top: 14,
              right: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule, color: Brand.blue, size: 16),
                    SizedBox(width: 6),
                    Text(
                      'الوصول خلال ٨ دقائق',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Positioned(
            bottom: 12,
            right: 14,
            child: Text(
              'مسار توضيحي • ليس تتبعًا مباشرًا',
              style: TextStyle(fontSize: 9, color: Brand.muted),
            ),
          ),
          Align(
            alignment: const Alignment(.16, -.05),
            child: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Brand.blue,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: Brand.blue.withValues(alpha: .2),
                    blurRadius: 15,
                  ),
                ],
              ),
              child: const Icon(
                Icons.directions_bus_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
          if (!compact)
            const Align(
              alignment: Alignment(-.53, .56),
              child: _MapLabel('ميدان دجلة'),
            ),
          if (!compact)
            const Align(
              alignment: Alignment(.63, -.58),
              child: _MapLabel('التجمع الخامس'),
            ),
        ],
      ),
    ),
  );
}

class _MapLabel extends StatelessWidget {
  const _MapLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: Brand.border),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
    ),
  );
}

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFECF0F5),
    );
    canvas.save();
    canvas.rotate(-.24);
    for (double x = -150; x < size.width + 200; x += 48) {
      for (double y = -100; y < size.height + 250; y += 44) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x + 5, y + 5, 35, 30),
            const Radius.circular(4),
          ),
          Paint()
            ..color = ((x + y).toInt() % 3 == 0
                ? const Color(0xFFDFEADD)
                : const Color(0xFFE0E6EF)),
        );
      }
    }
    canvas.restore();
    final road = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16;
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height * .66)
        ..lineTo(size.width * .45, size.height * .40)
        ..lineTo(size.width, size.height * .48),
      road,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .25, 0)
        ..lineTo(size.width * .42, size.height * .50)
        ..lineTo(size.width * .73, size.height),
      road,
    );
    final river = Path()
      ..moveTo(size.width * .03, 0)
      ..cubicTo(
        size.width * .32,
        size.height * .3,
        -20,
        size.height * .55,
        size.width * .1,
        size.height,
      );
    canvas.drawPath(
      river,
      Paint()
        ..color = const Color(0xFFC7E9F4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 23,
    );
    final route = Path()
      ..moveTo(size.width * .23, size.height * .73)
      ..lineTo(size.width * .38, size.height * .61)
      ..lineTo(size.width * .52, size.height * .62)
      ..lineTo(size.width * .59, size.height * .43)
      ..lineTo(size.width * .75, size.height * .38)
      ..lineTo(size.width * .82, size.height * .20);
    canvas.drawPath(
      route,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      route,
      Paint()
        ..color = Brand.blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
    for (final point in [
      Offset(size.width * .23, size.height * .73),
      Offset(size.width * .82, size.height * .20),
    ]) {
      canvas.drawCircle(point, 8, Paint()..color = Colors.white);
      canvas.drawCircle(point, 5, Paint()..color = Brand.blue);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
