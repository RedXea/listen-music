import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Волновая полоса прогресса: проигранные столбики зелёные, остальные —
/// полупрозрачные белые. Используется и в большом плеере, и в мини-баре,
/// чтобы оба выглядели частью одного интерфейса.
class WaveformProgress extends StatelessWidget {
  const WaveformProgress({
    super.key,
    required this.progress,
    required this.seed,
    required this.height,
    required this.onSeek,
    this.barWidth = 2.2,
    this.gap = 2.2,
    this.playedColor = SpColor.greenBright,
    this.restColor,
    this.restAlpha = 0.40,
  });

  final double progress;
  final int seed;
  final double height;
  final ValueChanged<double> onSeek;
  final double barWidth;
  final double gap;
  final Color playedColor;
  final Color? restColor;
  final double restAlpha;

  void _seek(Offset local, double width) {
    if (width <= 0) return;
    onSeek((local.dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _seek(d.localPosition, width),
          onHorizontalDragStart: (d) => _seek(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _seek(d.localPosition, width),
          child: SizedBox(
            height: height,
            width: width,
            child: CustomPaint(
              painter: _WaveformPainter(
                progress: progress,
                seed: seed,
                height: height,
                barWidth: barWidth,
                gap: gap,
                playedColor: playedColor,
                restColor: restColor ?? Colors.white,
                restAlpha: restAlpha,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.progress,
    required this.seed,
    required this.height,
    required this.barWidth,
    required this.gap,
    required this.playedColor,
    required this.restColor,
    required this.restAlpha,
  });

  final double progress;
  final int seed;
  final double height;
  final double barWidth;
  final double gap;
  final Color playedColor;
  final Color restColor;
  final double restAlpha;

  double _noise(int i) {
    var x = (seed ^ (i * 0x9E3779B1)) & 0x7FFFFFFF;
    x = ((x ^ (x >> 13)) * 0x5BD1E995) & 0x7FFFFFFF;
    x = (x ^ (x >> 15)) & 0x7FFFFFFF;
    return (x % 10000) / 10000.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final count = math.max(8, (size.width / (barWidth + gap)).floor());
    final step = size.width / count;
    final center = size.height / 2;
    final playedPaint = Paint()..color = playedColor;
    final restPaint = Paint()..color = restColor.withValues(alpha: restAlpha);

    for (var i = 0; i < count; i++) {
      final t = i / (count - 1);
      // Медленная волна плюс зерно: как у настоящей дорожки — основная
      // масса столбиков низкая, изредка проскакивают короткие пики.
      final swell = 0.34 + 0.14 * math.sin(t * math.pi * 2.7 + seed * 0.0007);
      final grain = 0.55 * _noise(i) + 0.25 * _noise(i * 7 + 13);
      var value = swell + grain * 0.55;
      final spike = _noise(i * 31 + 5);
      if (spike > 0.90) {
        value += 0.40 * (spike - 0.90) / 0.10;
      } else if (spike < 0.10) {
        value *= 0.55;
      }
      final barHeight = math.max(
        barWidth + 0.8,
        value.clamp(0.12, 1.0) * size.height,
      );
      final x = i * step + (step - barWidth) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, center - barHeight / 2, barWidth, barHeight),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, t <= progress ? playedPaint : restPaint);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.seed != seed ||
      old.height != height ||
      old.playedColor != playedColor ||
      old.restColor != restColor ||
      old.restAlpha != restAlpha;
}
