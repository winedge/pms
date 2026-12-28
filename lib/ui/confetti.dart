import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Two seconds of falling paper over the whole app. Touches pass through it.
void showConfetti(OverlayState overlay) {
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(seconds: 2),
          onEnd: () => entry
            ..remove()
            ..dispose(),
          builder: (_, t, _) =>
              CustomPaint(size: Size.infinite, painter: ConfettiPainter(t)),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

class ConfettiPainter extends CustomPainter {
  const ConfettiPainter(this.t);

  /// From 0 to 1.
  final double t;

  static const _colors = [
    AppColors.emerald,
    AppColors.mint,
    AppColors.amber,
    AppColors.heroMid,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // The same seed for every frame keeps each piece on its own path.
    final random = Random(7);
    final fade = ((1 - t) / .25).clamp(0.0, 1.0);
    for (var i = 0; i < 120; i++) {
      final x = random.nextDouble() * size.width;
      final wait = random.nextDouble() * .3;
      final speed = .8 + random.nextDouble() * .6;
      final sway = random.nextDouble() * 2 * pi;
      final spin = (random.nextDouble() - .5) * 14;
      final width = 6 + random.nextDouble() * 5;
      final fall = t - wait;
      if (fall <= 0) continue;
      canvas
        ..save()
        ..translate(
          x + sin(sway + fall * 7) * 18,
          -20 + size.height * speed * (.7 * fall + .9 * fall * fall),
        )
        ..rotate(sway + spin * fall)
        // Turning over makes flat paper look narrower.
        ..scale(1, cos(sway + spin * 1.5 * fall))
        ..drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: width,
            height: width * 1.6,
          ),
          Paint()..color = _colors[i % _colors.length].withValues(alpha: fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter old) => old.t != t;
}
