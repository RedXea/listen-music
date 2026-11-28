import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme.dart';

/// Волновая полоса прогресса: проигранные столбики зелёные, остальные —
/// полупрозрачные белые. Используется и в большом плеере, и в мини-баре,
/// чтобы оба выглядели частью одного интерфейса.
///
/// Перемотка анимирована: под пальцем/курсором появляется бегунок, столбики
/// рядом «вздрагивают», а после отпускания от точки перемотки расходится
/// мягкая волна. Позиция не прыгает — она плавно доезжает до нового места.
class WaveformProgress extends StatefulWidget {
  const WaveformProgress({
    super.key,
    required this.progress,
    required this.seed,
    required this.height,
    required this.onSeek,
    this.onSeekEnd,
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

  /// Вызывается, когда пользователь закончил перемотку (отпустил палец).
  final ValueChanged<double>? onSeekEnd;
  final double barWidth;
  final double gap;
  final Color playedColor;
  final Color? restColor;
  final double restAlpha;

  @override
  State<WaveformProgress> createState() => _WaveformProgressState();
}

class _WaveformProgressState extends State<WaveformProgress>
    with SingleTickerProviderStateMixin {
  static const Duration _pulseDuration = Duration(milliseconds: 540);
  static const Duration _seekLock = Duration(milliseconds: 900);
  static const Duration _liveSeekStep = Duration(milliseconds: 140);

  late final Ticker _ticker = createTicker(_onTick);

  /// Плавно показываемая позиция (может отставать от реальной).
  double _display = 0;
  double _target = 0;

  /// Позиция под пальцем во время перемотки; null — обычное воспроизведение.
  double? _drag;

  /// 0 — волны нет, (0..1) — фаза расходящегося круга.
  double _pulse = 0;
  double _pulseAt = 0;

  DateTime _lastTick = DateTime.now();
  DateTime? _lockUntil;
  DateTime? _lastLiveSeek;
  double? _lastSeekAt;

  @override
  void initState() {
    super.initState();
    _display = widget.progress.clamp(0.0, 1.0);
    _target = _display;
  }

  @override
  void didUpdateWidget(covariant WaveformProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed) {
      // Новый трек — новую позицию показываем сразу, без «переезда» с
      // прошлой песни.
      _display = widget.progress.clamp(0.0, 1.0);
      _target = _display;
      _drag = null;
      _pulse = 0;
      _lockUntil = null;
      _stopTicker();
      return;
    }
    if (_drag != null) return;
    final now = DateTime.now();
    // После перемотки плееру нужно время, чтобы отдать новую позицию.
    // В это окно не откатываем бегунок назад.
    if (_lockUntil != null && now.isBefore(_lockUntil!)) return;
    _lockUntil = null;
    _target = widget.progress.clamp(0.0, 1.0);
    if ((_target - _display).abs() > 0.0005) _ensureTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _fraction(Offset local, double width) {
    if (width <= 0) return 0;
    return (local.dx / width).clamp(0.0, 1.0);
  }

  void _ensureTicker() {
    if (_ticker.isActive) return;
    _lastTick = DateTime.now();
    _ticker.start();
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
  }

  void _onTick(Duration _) {
    final now = DateTime.now();
    final dt = now.difference(_lastTick).inMicroseconds / 1000000;
    _lastTick = now;
    if (!mounted) return;
    var changed = false;

    if (_drag == null) {
      if (_lockUntil != null && now.isAfter(_lockUntil!)) {
        _lockUntil = null;
        _target = widget.progress.clamp(0.0, 1.0);
      }
      final diff = _target - _display;
      if (diff.abs() > 0.0004) {
        // Экспоненциальное сглаживание, независимое от частоты кадров.
        _display += diff * (1 - math.exp(-dt * 16));
        changed = true;
      } else if (_display != _target) {
        _display = _target;
        changed = true;
      }
    }

    if (_pulse > 0) {
      _pulse += dt / (_pulseDuration.inMilliseconds / 1000);
      if (_pulse >= 1) _pulse = 0;
      changed = true;
    }

    if (changed) setState(() {});
    if (_drag == null &&
        _pulse == 0 &&
        (_display - _target).abs() <= 0.0004) {
      _stopTicker();
    }
  }

  void _liveSeek(double fraction, {bool force = false}) {
    final now = DateTime.now();
    final last = _lastLiveSeek;
    if (!force &&
        last != null &&
        now.difference(last) < _liveSeekStep) {
      return;
    }
    _lastLiveSeek = now;
    _lastSeekAt = fraction;
    widget.onSeek(fraction);
  }

  void _begin(Offset local, double width) {
    final f = _fraction(local, width);
    _stopTicker();
    setState(() {
      _drag = f;
      _display = f;
      _target = f;
    });
    _liveSeek(f, force: true);
  }

  void _update(Offset local, double width) {
    final f = _fraction(local, width);
    setState(() {
      _drag = f;
      _display = f;
      _target = f;
    });
    _liveSeek(f);
  }

  void _end() {
    final f = _drag;
    if (f == null) return;
    setState(() {
      _drag = null;
      _target = f;
      _display = f;
    });
    _lockUntil = DateTime.now().add(_seekLock);
    if (_lastSeekAt == null || (_lastSeekAt! - f).abs() > 0.0005) {
      widget.onSeek(f);
    }
    widget.onSeekEnd?.call(f);
    _pulseAt = f;
    _pulse = 0.001;
    _ensureTicker();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _begin(d.localPosition, width),
          onTapUp: (_) => _end(),
          onTapCancel: () {},
          onHorizontalDragStart: (d) => _begin(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _update(d.localPosition, width),
          onHorizontalDragEnd: (_) => _end(),
          onHorizontalDragCancel: _end,
          child: SizedBox(
            height: widget.height,
            width: width,
            child: CustomPaint(
              painter: _WaveformPainter(
                progress: _display,
                seed: widget.seed,
                height: widget.height,
                barWidth: widget.barWidth,
                gap: widget.gap,
                playedColor: widget.playedColor,
                restColor: widget.restColor ?? Colors.white,
                restAlpha: widget.restAlpha,
                preview: _drag,
                pulse: _pulse,
                pulseFraction: _pulseAt,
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
    required this.preview,
    required this.pulse,
    required this.pulseFraction,
  });

  final double progress;
  final int seed;
  final double height;
  final double barWidth;
  final double gap;
  final Color playedColor;
  final Color restColor;
  final double restAlpha;
  final double? preview;
  final double pulse;
  final double pulseFraction;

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
    final barPaint = Paint();
    final cursor = preview;

    for (var i = 0; i < count; i++) {
      final t = count <= 1 ? 0.0 : i / (count - 1);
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
      var barHeight = math.max(
        barWidth + 0.8,
        value.clamp(0.12, 1.0) * size.height,
      );

      // Столбики рядом с бегунком подрастают — видно, куда именно
      // перемотается трек.
      var proximity = 0.0;
      if (cursor != null) {
        final d = (t - cursor).abs();
        proximity = (1 - d / 0.085).clamp(0.0, 1.0);
        proximity = proximity * proximity * (3 - 2 * proximity);
        if (proximity > 0) {
          barHeight = math.min(size.height, barHeight * (1 + 0.5 * proximity));
        }
      }

      final x = i * step + (step - barWidth) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, center - barHeight / 2, barWidth, barHeight),
        Radius.circular(barWidth / 2),
      );

      final played = t <= progress;
      if (!played && cursor != null && t <= cursor) {
        // Предпросмотр перемотки: зелёная заливка до курсора.
        barPaint.color = Color.lerp(
          restColor.withValues(alpha: restAlpha),
          playedColor.withValues(alpha: 0.85),
          0.9,
        )!;
      } else {
        barPaint.color = played
            ? playedColor
            : restColor.withValues(alpha: restAlpha);
      }
      if (proximity > 0) {
        barPaint.color = Color.lerp(
          barPaint.color,
          Colors.white,
          0.35 * proximity,
        )!;
      }
      canvas.drawRRect(rect, barPaint);
    }

    final marker = cursor ?? (pulse > 0 ? pulseFraction : null);
    if (marker != null) {
      final x = (marker * size.width).clamp(0.0, size.width);
      final glow = Paint()
        ..color = playedColor.withValues(alpha: 0.55)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawLine(Offset(x, 1.5), Offset(x, size.height - 1.5), glow);
      final line = Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, 1.5), Offset(x, size.height - 1.5), line);
    }

    if (pulse > 0 && pulse < 1) {
      final x = (pulseFraction * size.width).clamp(0.0, size.width);
      final radius = 3 + 18 * pulse;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * (1 - pulse) + 0.6
        ..color = playedColor.withValues(alpha: (1 - pulse) * 0.75);
      canvas.drawCircle(Offset(x, size.height / 2), radius, ring);
      final inner = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = playedColor.withValues(alpha: (1 - pulse) * 0.45);
      canvas.drawCircle(Offset(x, size.height / 2), radius * 0.55, inner);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.seed != seed ||
      old.height != height ||
      old.playedColor != playedColor ||
      old.restColor != restColor ||
      old.restAlpha != restAlpha ||
      old.preview != preview ||
      old.pulse != pulse ||
      old.pulseFraction != pulseFraction;
}
