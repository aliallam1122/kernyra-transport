import 'package:flutter/material.dart';

abstract final class Brand {
  static const ink = Color(0xFF090F1E);
  static const blue = Color(0xFF506FFD);
  static const cyan = Color(0xFF27CFF3);
  static const background = Color(0xFFF5F7FA);
  static const muted = Color(0xFF7A8598);
  static const border = Color(0xFFE7EBF3);
  static ThemeData get theme => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'IBMPlex',
    scaffoldBackgroundColor: background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: blue,
      brightness: Brightness.light,
      primary: blue,
      surface: Colors.white,
      onSurface: ink,
    ),
    textTheme: const TextTheme(bodyMedium: TextStyle(color: ink, height: 1.6)),
    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 54),
        backgroundColor: blue,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(
          fontFamily: 'IBMPlex',
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: blue.withValues(alpha: .10),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'IBMPlex',
          fontSize: 11,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.bold
              : FontWeight.normal,
          color: s.contains(WidgetState.selected) ? blue : muted,
        ),
      ),
    ),
  );
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: const BorderSide(color: Brand.border),
    ),
    child: Padding(padding: padding, child: child),
  );
}
