import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/rhythm_state.dart';
import '../core/track_palette.dart';
import 'theme.dart';
import 'widgets/waveform_progress.dart';
import 'player_controller.dart';

/// Полноэкранная светомузыка: весь экран занят светом, который рисуется
/// из реального спектра трека. Обычные панели плеера спрятаны, остаются только
/// обложка-пластинка и минимальное управление внизу.
class LightShow extends StatefulWidget {
  const LightShow({
    super.key,
    required this.controller,
    required this.track,
    required this.glow,
    required this.palette,
    required this.onExit,
  });

  final PlayerController controller;
  final YmTrack track;
  final ValueListenable<RhythmState> glow;
  final TrackPalette palette;
  final VoidCallback onExit;

  @override
  State<LightShow> createState() => _LightShowState();
}

class _LightShowState extends State<LightShow> {
  bool _lowPower = false;
  int _slowFrames = 0;

  PlayerController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || _lowPower) return;
    var slow = 0;
    for (final t in timings) {
      final ms = t.buildDuration.inMilliseconds + t.rasterDuration.inMilliseconds;
      if (ms > 45) slow++;
    }
    // Раньше ждали 60 медленных кадров — на 4K это почти две секунды
    // Slide-шоу. Теперь упрощаем сцену после дюжины тяжёлых кадров.
    _slowFrames = slow > 0 ? _slowFrames + 1 : 0;
    if (_slowFrames > 12) {
      unawaited(diagLog('LIGHTSHOW_LOW_POWER slow=$_slowFrames'));
      setState(() => _lowPower = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final short = math.min(size.width, size.height);
    final cover = (short * 0.30).clamp(120.0, 380.0);
    final track = widget.track;
    final url = track.coverUrl('700x700');
    // Обложку строим один раз за сборку: AnimatedBuilder дёргается 30 раз
    // в секунду, и пересоздавать Image.network на каждом кадре незачем.
    final disc = _lightDisc(url, cover);

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _LightShowPainter(
              widget.glow,
              widget.palette,
              _lowPower,
              controller.playerStyle.reaction,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        Center(
          child: AnimatedBuilder(
            animation: widget.glow,
            builder: (context, child) {
              final s = widget.glow.value;
              final beat = s.live ? s.beat.clamp(0.0, 1.0) : 0;
              final level = s.live ? s.level.clamp(0.0, 1.0) : 0;
              final bounce = (beat * 0.9 + level * 0.1) *
                  controller.playerStyle.pulse;
              return Transform.scale(
                scale: 1 + 0.06 * bounce,
                child: child,
              );
            },
            child: disc,
          ),
        ),
        Positioned(
          top: 18,
          left: 24,
          child: _lightCaption(track),
        ),
        Positioned(
          top: 20,
          right: 20,
          child: Row(
            children: [
              _exitButton('Выйти из светомузыки', Icons.fullscreen_exit_rounded,
                  widget.onExit),
              const SizedBox(width: 8),
              _exitButton('Закрыть плеер', Icons.close_rounded, () {
                widget.onExit();
                Navigator.of(context).maybePop();
              }),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _LightControls(
            controller: controller,
            track: track,
            onExit: widget.onExit,
          ),
        ),
      ],
    );
  }

  Widget _lightDisc(String url, double size) {
    final fallback = Container(
      color: const Color(0xFF101115),
      child: const Icon(Icons.music_note, size: 60, color: SpColor.textMuted),
    );
    final art = url.isEmpty
        ? fallback
        : Image.network(
            url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallback,
          );
    final accent = widget.palette.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF060709),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.42),
            blurRadius: size * 0.28,
            spreadRadius: size * 0.04,
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(size * 0.035),
        child: ClipOval(
          // В полноэкранном режиме не крутим обложку отдельным ticker-ом:
          // это заставляет Flutter перерисовывать крупный слой 60 раз в секунду.
          child: RepaintBoundary(child: art),
        ),
      ),
    );
  }

  Widget _lightCaption(YmTrack track) {
    return IgnorePointer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'СВЕТОМУЗЫКА',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 3.2,
              color: Color(0x8FFFFFFF),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              track.artists,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xB0FFFFFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _exitButton(String tooltip, IconData icon, VoidCallback onPressed) {
    return Material(
      color: Colors.black.withValues(alpha: 0.36),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 22, color: Colors.white.withValues(alpha: 0.82)),
        onPressed: onPressed,
      ),
    );
  }
}

class _LightControls extends StatelessWidget {
  const _LightControls({
    required this.controller,
    required this.track,
    required this.onExit,
  });

  final PlayerController controller;
  final YmTrack track;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xB3000000), Color(0xE6000000)],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      padding: EdgeInsets.only(
        left: wide ? 48 : 18,
        right: wide ? 48 : 18,
        top: 36,
        bottom: 22,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!wide)
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          const SizedBox(height: 12),
          _Progress(controller: controller, track: track),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _soft(Icons.shuffle_rounded, 'Перемешать', controller.shuffle,
                  controller.toggleShuffle),
              const SizedBox(width: 14),
              _orb(Icons.skip_previous_rounded, 'Предыдущий', 42,
                  controller.prev),
              const SizedBox(width: 18),
              SpPlayButton(
                size: 60,
                background: Colors.white,
                foreground: const Color(0xFF101010),
                playing: controller.playing,
                loading: controller.loading,
                onPressed: controller.toggle,
                tooltip: controller.playing ? 'Пауза' : 'Слушать',
              ),
              const SizedBox(width: 18),
              _orb(Icons.skip_next_rounded, 'Следующий', 42,
                  () => controller.next()),
              const SizedBox(width: 14),
              _soft(Icons.fullscreen_exit_rounded, 'Выйти из светомузыки',
                  false, onExit),
            ],
          ),
        ],
      ),
    );
  }

  Widget _soft(IconData icon, String tooltip, bool active, VoidCallback action) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(
        icon,
        size: 20,
        color: active
            ? (controller.playerStyle.accentColor ?? SpColor.greenBright)
            : Colors.white.withValues(alpha: 0.55),
      ),
      onPressed: action,
    );
  }

  Widget _orb(IconData icon, String tooltip, double size, VoidCallback action) {
    return Material(
      color: Colors.white.withValues(alpha: 0.10),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        iconSize: size * 0.55,
        color: Colors.white,
        icon: Icon(icon),
        onPressed: action,
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.controller, required this.track});

  final PlayerController controller;
  final YmTrack track;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: controller.player.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? controller.player.position;
        final total =
            totalDuration(controller.player.duration, track.duration);
        final maxMs = total.inMilliseconds;
        final progress =
            maxMs <= 0 ? 0.0 : (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
        return Row(
          children: [
            SizedBox(
              width: 42,
              child: Text(
                fmtDuration(pos),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xB4FFFFFF),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: WaveformProgress(
                progress: progress,
                seed: track.id + track.title.hashCode,
                height: 24,
                playedColor:
                    controller.playerStyle.accentColor ?? SpColor.greenBright,
                restAlpha: 0.28,
                onSeek: (fraction) {
                  if (maxMs <= 0) return;
                  controller.seek(
                    Duration(milliseconds: (maxMs * fraction).round()),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 42,
              child: Text(
                fmtDuration(total),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xB4FFFFFF),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Сам свет: лучи, кольца и «лепестки» спектра поверх тёмной сцены.
/// Всё считается из [RhythmState], который готовит [/ReactiveBackdrop].
class _LightShowPainter extends CustomPainter {
  _LightShowPainter(this.glow, this.palette, this.lowPower, this.reaction)
    : super(repaint: glow);

  final ValueListenable<RhythmState> glow;
  final TrackPalette palette;
  final bool lowPower;
  final double reaction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final s = glow.value;
    final w = size.width;
    final h = size.height;
    final short = math.min(w, h);
    final rect = Offset.zero & size;
    final live = s.live;
    final r = reaction.clamp(0.0, 2.0);
    final bass = live ? (s.bass * r).clamp(0.0, 1.0) : 0.0;
    final mid = live ? (s.mid * r).clamp(0.0, 1.0) : 0.0;
    final high = live ? (s.high * r).clamp(0.0, 1.0) : 0.0;
    final level = live ? (s.level * r).clamp(0.0, 1.0) : 0.0;
    final beat = live ? (s.beat * r).clamp(0.0, 1.0) : 0.0;
    final prev = live ? (s.previousBeat * r).clamp(0.0, 1.0) : 0.0;
    final center = Offset(w * 0.5, h * 0.5);

    // Одна сплошная заливка вместо полноэкранного градиента: на 4K это
    // самый дорогой кадр, а разница глазом почти не читается.
    canvas.drawRect(rect, Paint()..color = const Color(0xFF05060A));

    // На Windows (и в «лёгком» режиме) рисуем только дешёвые примитивы.
    // RadialGradient.createShader + BlendMode.plus на 4K заставляют Skia
    // компилировать и перерисовывать тяжёлые шейдеры первые ~20 кадров,
    // из-за чего светомузыка заметно подтормаживает именно на ПК.
    if (Platform.isWindows || lowPower) {
      _paintSimple(
        canvas,
        s,
        center,
        short,
        bass,
        mid,
        high,
        level,
        beat,
        prev,
      );
      return;
    }

    // Два мягких пятна в цветах обложки — «дымка» за пластинкой. Два
    // градиента вместо прежних пяти полноэкранных — выглядит ярко, но
    // почти не грузит GPU.
    final washRadius = short * (0.56 + 0.12 * bass + 0.14 * beat);
    final washRect = Rect.fromCircle(center: center, radius: washRadius);
    canvas.drawCircle(
      center,
      washRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(palette.accent, palette.glow, 0.25 + beat * 0.40)!
                .withValues(
              alpha: (0.28 + 0.20 * level + 0.30 * beat).clamp(0.0, 0.72),
            ),
            Colors.transparent,
          ],
        ).createShader(washRect),
    );
    if (!lowPower) {
      final at = Offset(
        w * (0.30 + 0.08 * math.sin(s.phase * 0.5)),
        h * 0.62,
      );
      final secondRadius = short * (0.44 + 0.12 * mid);
      canvas.drawCircle(
        at,
        secondRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              palette.accentAlt.withValues(
                alpha: (0.10 + 0.16 * mid + 0.18 * beat).clamp(0.0, 0.42),
              ),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: at, radius: secondRadius)),
      );
    }

    // Лучи теперь просто линии с opaque-цветом: раньше для каждого луча
    // создавался отдельный градиентный shader, и это душило GPU.
    final rays = lowPower ? 12 : 28;
    final inner = short * 0.23;
    final outerBase = short * (0.64 + 0.16 * bass + 0.12 * beat);
    final rayPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(s.phase * 0.16);
    for (var i = 0; i < rays; i++) {
      final t = i / rays;
      final angle = t * math.pi * 2;
      var energy = 0.5 + 0.5 * math.sin(t * math.pi * 10 + s.phase * 1.1);
      energy = energy * (0.45 + 0.55 * bass) +
          (0.5 + 0.5 * math.sin(t * math.pi * 16 - s.phase * 1.7)) * high * 0.4;
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      final outer = outerBase * (0.85 + 0.15 * energy);
      rayPaint
        ..strokeWidth = short * (0.005 + 0.014 * energy)
        ..color =
            Color.lerp(palette.accent, palette.glow, energy)!.withValues(
          alpha: (0.08 + 0.28 * energy + 0.20 * beat).clamp(0.0, 0.62),
        );
      canvas.drawLine(
        Offset(dx * inner, dy * inner),
        Offset(dx * outer, dy * outer),
        rayPaint,
      );
    }
    canvas.restore();

    // Кольцо столбиков-спектра вокруг пластинки.
    final bars = lowPower ? 24 : 48;
    final ringRadius = short * 0.215;
    final barPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(2.0, short * 0.0042)
      ..blendMode = BlendMode.plus;
    for (var i = 0; i < bars; i++) {
      final t = i / bars;
      final angle = t * math.pi * 2 - math.pi / 2;
      var v = 0.14 +
          bass * 0.62 * (0.5 + 0.5 * math.sin(t * math.pi * 8 + s.phase)) +
          mid * 0.38 * (0.5 + 0.5 * math.sin(t * math.pi * 14 - s.phase * 1.6)) +
          high * 0.24 * (0.5 + 0.5 * math.sin(t * math.pi * 20 + s.phase * 2.1));
      v = v.clamp(0.0, 1.0);
      final len = short * (0.012 + 0.12 * v + 0.05 * beat);
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      final color = Color.lerp(palette.accent, palette.accentAlt, t)!;
      canvas.drawLine(
        center + Offset(dx * ringRadius, dy * ringRadius),
        center + Offset(dx * (ringRadius + len), dy * (ringRadius + len)),
        barPaint
          ..color = color.withValues(alpha: (0.18 + 0.60 * v + 0.24 * beat)
              .clamp(0.0, 0.90)),
      );
    }

    // Ударные волны без дополнительного полноэкранного смешивания.
    if (live) {
      final ringPaint = Paint()..style = PaintingStyle.stroke;
      for (final pulse in [
        (1 - beat, beat, palette.glow),
        (1 - prev, prev, palette.accentAlt),
      ]) {
        final progress = pulse.$1;
        final strength = pulse.$2;
        final color = pulse.$3;
        if (strength <= 0.03 || progress <= 0 || progress >= 1) continue;
        canvas.drawCircle(
          center,
          short * (0.23 + 0.62 * progress),
          ringPaint
            ..strokeWidth = 1.6 + 4.0 * strength
            ..color = color.withValues(alpha: 0.38 * strength),
        );
      }
    }
  }

  /// Бюджетный вариант сцены: сплошные круги вместо градиентных шейдеров
  /// и обычное смешивание вместо `plus`. На 4K это в разы дешевле, а после
  /// небольшой потери «мягкости» картинка остаётся яркой и ритмичной.
  void _paintSimple(
    Canvas canvas,
    RhythmState s,
    Offset center,
    double short,
    double bass,
    double mid,
    double high,
    double level,
    double beat,
    double prev,
  ) {
    final base = washColor(0);
    final washRadius = short * (0.56 + 0.12 * bass + 0.14 * beat);
    for (var i = 0; i < 7; i++) {
      final t = 1 - i / 7;
      canvas.drawCircle(
        center,
        washRadius * (0.34 + 0.66 * t),
        Paint()
          ..color = base.withValues(
            alpha: (0.035 + 0.035 * level + 0.055 * beat) * t,
          ),
      );
    }

    final at = Offset(
      center.dx - short * (0.18 + 0.04 * math.sin(s.phase * 0.5)),
      center.dy + short * 0.12,
    );
    for (var i = 0; i < 5; i++) {
      final t = 1 - i / 5;
      canvas.drawCircle(
        at,
        short * (0.20 + 0.24 * t + 0.06 * mid),
        Paint()
          ..color = palette.accentAlt.withValues(
            alpha: (0.05 + 0.06 * mid + 0.08 * beat) * t,
          ),
      );
    }

    final rays = 16;
    final inner = short * 0.23;
    final outerBase = short * (0.64 + 0.16 * bass + 0.12 * beat);
    final rayPaint = Paint()..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(s.phase * 0.16);
    for (var i = 0; i < rays; i++) {
      final t = i / rays;
      final angle = t * math.pi * 2;
      var energy = 0.5 + 0.5 * math.sin(t * math.pi * 10 + s.phase * 1.1);
      energy = energy * (0.45 + 0.55 * bass) +
          (0.5 + 0.5 * math.sin(t * math.pi * 16 - s.phase * 1.7)) * high * 0.4;
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      final outer = outerBase * (0.85 + 0.15 * energy);
      rayPaint
        ..strokeWidth = short * (0.004 + 0.012 * energy)
        ..color = washColor(energy).withValues(
          alpha: (0.10 + 0.26 * energy + 0.18 * beat).clamp(0.0, 0.55),
        );
      canvas.drawLine(
        Offset(dx * inner, dy * inner),
        Offset(dx * outer, dy * outer),
        rayPaint,
      );
    }
    canvas.restore();

    final bars = 32;
    final ringRadius = short * 0.215;
    final barPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(2.0, short * 0.0042);
    for (var i = 0; i < bars; i++) {
      final t = i / bars;
      final angle = t * math.pi * 2 - math.pi / 2;
      var v = 0.14 +
          bass * 0.62 * (0.5 + 0.5 * math.sin(t * math.pi * 8 + s.phase)) +
          mid * 0.38 * (0.5 + 0.5 * math.sin(t * math.pi * 14 - s.phase * 1.6)) +
          high * 0.24 * (0.5 + 0.5 * math.sin(t * math.pi * 20 + s.phase * 2.1));
      v = v.clamp(0.0, 1.0);
      final len = short * (0.012 + 0.12 * v + 0.05 * beat);
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      barPaint.color = Color.lerp(palette.accent, palette.accentAlt, t)!
          .withValues(alpha: (0.20 + 0.58 * v + 0.22 * beat).clamp(0.0, 0.9));
      canvas.drawLine(
        center + Offset(dx * ringRadius, dy * ringRadius),
        center + Offset(dx * (ringRadius + len), dy * (ringRadius + len)),
        barPaint,
      );
    }

    final ringPaint = Paint()..style = PaintingStyle.stroke;
    for (final pulse in [
      (1 - beat, beat, palette.glow),
      (1 - prev, prev, palette.accentAlt),
    ]) {
      final progress = pulse.$1;
      final strength = pulse.$2;
      if (strength <= 0.03 || progress <= 0 || progress >= 1) continue;
      canvas.drawCircle(
        center,
        short * (0.23 + 0.62 * progress),
        ringPaint
          ..strokeWidth = 1.6 + 4.0 * strength
          ..color = pulse.$3.withValues(alpha: 0.38 * strength),
      );
    }
  }

  Color washColor(double t) => Color.lerp(palette.accent, palette.glow, t)!;

  @override
  bool shouldRepaint(_LightShowPainter old) =>
      old.glow != glow ||
      old.palette != palette ||
      old.lowPower != lowPower ||
      old.reaction != reaction;
}
