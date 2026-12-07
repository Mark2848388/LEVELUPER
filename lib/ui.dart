import 'dart:math' as math;
import 'package:flutter/material.dart';

const kPurple = Color(0xFF6D4AFF);
const kIndigo = Color(0xFF3B2BD9);
const kSky = Color(0xFF5BC8F5);
const kAreaColors = <Color>[
  Color(0xFFFF6B6B),
  Color(0xFF6D4AFF),
  Color(0xFF2EC4B6),
  Color(0xFFFFB84D),
  Color(0xFF4DA3FF),
  Color(0xFFE56BD2),
];
const kHeroGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF8266FF), Color(0xFF3B2BD9)],
);

ThemeData buildTheme(bool dark) {
  final scheme = ColorScheme.fromSeed(
    seedColor: kPurple,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(surface: dark ? const Color(0xFF161529) : Colors.white);
  final bg = dark ? const Color(0xFF0C0B1A) : const Color(0xFFF4F3FB);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      height: 68,
      indicatorColor: kPurple.withValues(alpha: .16),
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark
          ? Colors.white.withValues(alpha: .07)
          : const Color(0xFFF0EEFA),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kPurple,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: kPurple,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

/// Кольцо прогресса с градиентом.
class RingPainter extends CustomPainter {
  RingPainter({
    required this.fraction,
    required this.colors,
    required this.track,
    required this.stroke,
  });
  final double fraction;
  final List<Color> colors;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final f = fraction.clamp(0.0, 1.0).toDouble();
    if (f <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: colors,
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * f, false, p);
  }

  @override
  bool shouldRepaint(covariant RingPainter old) =>
      old.fraction != fraction || old.stroke != stroke || old.track != track;
}

class Ring extends StatelessWidget {
  const Ring({
    super.key,
    required this.fraction,
    required this.size,
    this.stroke = 12,
    this.colors = const [kSky, kPurple],
    this.track,
    this.child,
  });
  final double fraction;
  final double size;
  final double stroke;
  final List<Color> colors;
  final Color? track;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = track ?? Theme.of(context).colorScheme.onSurface.withValues(alpha: .08);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: RingPainter(fraction: fraction, colors: colors, track: t, stroke: stroke),
        child: Center(child: child),
      ),
    );
  }
}

/// Круговая диаграмма из нескольких сегментов.
class DonutPainter extends CustomPainter {
  DonutPainter({
    required this.values,
    required this.colors,
    required this.track,
    required this.stroke,
  });
  final List<double> values;
  final List<Color> colors;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;
    final active = values.where((v) => v > 0).length;
    final gap = active > 1 ? 0.07 : 0.0;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v <= 0) continue;
      final sweep = v / total * math.pi * 2;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = colors[i % colors.length];
      final s = math.max(sweep - gap, 0.02);
      canvas.drawArc(rect, start + gap / 2, s, false, p);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter old) => true;
}

class Donut extends StatelessWidget {
  const Donut({
    super.key,
    required this.values,
    required this.colors,
    required this.size,
    this.stroke = 22,
    this.child,
  });
  final List<double> values;
  final List<Color> colors;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final track = Theme.of(context).colorScheme.onSurface.withValues(alpha: .07);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: DonutPainter(values: values, colors: colors, track: track, stroke: stroke),
        child: Center(child: child),
      ),
    );
  }
}
