import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/widgets.dart';

import '../core/theme/app_colors.dart';

/// The matter of the paywall's night: a fine grain and an edge lit from the
/// top. The paywall stays the same dark in every theme, the one place the app
/// speaks with light (the sunrise) rather than with its theme's glass.

/// A fine grain over a dark surface, so it reads as matter, not as a flat
/// fill. Drawn once: the seed is fixed, so the grain never shimmers.
class NightGrainPainter extends CustomPainter {
  const NightGrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Even and fine: half-point specks at a few percent, light and dark in
    // equal number, so the grain reads as matter and never as dust on a glow.
    final random = math.Random(28);
    final count = (size.width * size.height / 28).clamp(0, 14000).toInt();
    final light = <Offset>[];
    final dark = <Offset>[];
    for (var i = 0; i < count; i++) {
      final point = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      (i.isEven ? light : dark).add(point);
    }
    canvas.drawPoints(
      PointMode.points,
      light,
      Paint()
        ..color = AppColors.white.withValues(alpha: 0.03)
        ..strokeWidth = 0.5,
    );
    canvas.drawPoints(
      PointMode.points,
      dark,
      Paint()
        ..color = AppColors.black.withValues(alpha: 0.05)
        ..strokeWidth = 0.5,
    );
  }

  @override
  bool shouldRepaint(NightGrainPainter oldDelegate) => false;
}

/// A hairline edge, lit where the light of the surface comes from and barely
/// there elsewhere.
class NightRimPainter extends CustomPainter {
  const NightRimPainter({
    required this.radius,
    this.begin = Alignment.topRight,
    this.end = Alignment.bottomLeft,
  });

  final double radius;
  final Alignment begin;
  final Alignment end;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: [
            AppColors.paywallAccentLight.withValues(alpha: 0.22),
            AppColors.white.withValues(alpha: 0.07),
            AppColors.white.withValues(alpha: 0.04),
          ],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(NightRimPainter old) =>
      old.radius != radius || old.begin != begin || old.end != end;
}
