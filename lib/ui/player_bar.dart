import 'dart:io';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/track_palette.dart';
import 'equalizer_sheet.dart';
import 'full_player.dart';
import 'lyrics_sheet.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';
import 'sleep_timer_sheet.dart';
import 'theme.dart';
import 'widgets/waveform_progress.dart';

/// Плеер-бар в стиле Spotify: на широких окнах — с контролами и перемоткой,
/// на телефоне — компактный мини-плеер с временем трека.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final track = controller.current;
        if (track == null) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 780
              ? _wide(context, track, box.maxWidth)
              : _mini(context, track, box.maxWidth),
        );
      },
    );
  }

  // ---------------------------------------------------------------- desktop

  Widget _wide(BuildContext context, YmTrack track, double width) {
    final liked = controller.isLiked(track);
    final leftWidth = (width * 0.27).clamp(220.0, 310.0);
    final rightWidth = (width * 0.30).clamp(210.0, 360.0);
    final showMore = width >= 900;
    final showDislike = width >= 1020;
    final showVolumeSlider = width >= 1100;
    final showEq = Platform.isAndroid;

    // Тот же язык, что и у большого плеера: плавающая карточка в цветах
    // обложки, круглая «пластинка», волновая перемотка и белая кнопка play.
    return _PaletteOf(
      url: track.coverUrl('400x400'),
      builder: (palette) {
        final tint = Color.lerp(palette.base, const Color(0xFF15171A), 0.35)!;
        final radius = BorderRadius.circular(22);
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
            // Высота фиксирована: bottomNavigationBar даёт свободные
            // ограничения, и без неё карточка растянулась бы на всё окно.
            child: SizedBox(
              height: 86,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tint, const Color(0xFF0C0D0F)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: palette.accent.withValues(alpha: 0.16),
                      blurRadius: 24,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: leftWidth,
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => showFullPlayer(context, controller),
                              customBorder: const CircleBorder(),
                              child: _MiniCover(
                                track: track,
                                palette: palette,
                                size: 56,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () =>
                                        showFullPlayer(context, controller),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.1,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    controller.error ?? track.artists,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: controller.error != null
                                          ? const Color(0xFFFF6B6B)
                                          : Colors.white.withValues(
                                              alpha: 0.62,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SpLikeButton(
                              liked: liked,
                              iconSize: 20,
                              onPressed: () => controller.toggleLike(track),
                            ),
                            if (showMore)
                              SpIconButton(
                                icon: Icons.more_horiz,
                                tooltip: 'Ещё',
                                onPressed: () => _showMenu(context, track),
                              ),
                          ],
                        ),
                      ),
                      Expanded(child: _centerControls(track, palette)),
                      SizedBox(
                        width: rightWidth,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (showDislike)
                              SpIconButton(
                                icon: Icons.heart_broken_outlined,
                                tooltip: 'Не нравится — пропустить',
                                iconSize: 20,
                                onPressed: controller.dislikeCurrent,
                              ),
                            SpIconButton(
                              icon: Icons.lyrics_outlined,
                              tooltip: 'Текст песни',
                              onPressed: () => showLyrics(context, controller),
                            ),
                            SpIconButton(
                              icon: Icons.queue_music,
                              tooltip: 'Очередь',
                              onPressed: () => showQueue(context, controller),
                            ),
                            if (showEq)
                              SpIconButton(
                                icon: Icons.equalizer,
                                tooltip: 'Эквалайзер',
                                onPressed: controller.equalizer == null
                                    ? null
                                    : () => showEqualizer(context, controller),
                              ),
                            if (showVolumeSlider)
                              _volumeControl(context, compact: true)
                            else
                              SpIconButton(
                                icon: controller.volume == 0
                                    ? Icons.volume_off
                                    : Icons.volume_up,
                                tooltip: 'Громкость',
                                onPressed: () => _showVolume(context),
                              ),
                            SpIconButton(
                              icon: Icons.keyboard_arrow_up_rounded,
                              tooltip: 'Открыть плеер',
                              iconSize: 26,
                              onPressed: () =>
                                  showFullPlayer(context, controller),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _centerControls(YmTrack track, TrackPalette palette) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SpIconButton(
              icon: Icons.shuffle,
              tooltip: 'Перемешать',
              iconSize: 19,
              active: controller.shuffle,
              onPressed: controller.toggleShuffle,
            ),
            SpIconButton(
              icon: Icons.skip_previous_rounded,
              tooltip: 'Предыдущий',
              iconSize: 25,
              onPressed: controller.prev,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SpPlayButton(
                size: 40,
                background: Colors.white,
                foreground: SpColor.black,
                playing: controller.playing,
                loading: controller.loading,
                onPressed: controller.toggle,
              ),
            ),
            SpIconButton(
              icon: Icons.skip_next_rounded,
              tooltip: 'Следующий',
              iconSize: 25,
              onPressed: () => controller.next(),
            ),
            SpIconButton(
              icon: Icons.repeat,
              tooltip: controller.repeatMode == PlayerRepeatMode.one
                  ? 'Повтор трека'
                  : controller.repeatMode == PlayerRepeatMode.all
                  ? 'Повтор очереди'
                  : 'Повтор выключен',
              iconSize: 19,
              active: controller.repeatMode != PlayerRepeatMode.off,
              badge: controller.repeatMode == PlayerRepeatMode.one ? '1' : null,
              onPressed: controller.cycleRepeat,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _WideProgress(
            controller: controller,
            track: track,
            palette: palette,
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ phone

  Widget _mini(BuildContext context, YmTrack track, double width) {
    final liked = controller.isLiked(track);
    final showLike = width >= 350;
    // Палитра берётся с той же обложки, что и в большом плеере, поэтому
    // бар и полноэкранный вид всегда в одном цвете.
    return _PaletteOf(
      url: track.coverUrl('400x400'),
      builder: (palette) => SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: _MiniBar(
            controller: controller,
            track: track,
            liked: liked,
            showLike: showLike,
            palette: palette,
            onOpen: () => showFullPlayer(context, controller),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- helpers

  Widget _volumeControl(BuildContext context, {required bool compact}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SpIconButton(
          icon: controller.volume == 0
              ? Icons.volume_off
              : controller.volume < 0.5
              ? Icons.volume_down
              : Icons.volume_up,
          tooltip: controller.volume == 0 ? 'Включить звук' : 'Выключить звук',
          iconSize: 20,
          size: compact ? 34 : 44,
          onPressed: controller.toggleMute,
        ),
        SizedBox(
          width: compact ? 92 : 120,
          child: SliderTheme(
            data: spSliderTheme(trackHeight: 3, thumbRadius: 5),
            child: Slider(
              value: controller.volume,
              onChanged: controller.setVolume,
            ),
          ),
        ),
      ],
    );
  }

  void _showMenu(BuildContext context, YmTrack track) {
    final liked = controller.isLiked(track);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: SpColor.cardHover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? SpColor.green : SpColor.textSecondary,
                ),
                title: Text(
                  liked ? 'Убрать из «Мне нравится»' : 'Мне нравится',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  controller.toggleLike(track);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.heart_broken_outlined,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Не нравится — пропустить'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  controller.dislikeCurrent();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.queue_music,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Очередь'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showQueue(context, controller);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.lyrics_outlined,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Текст песни'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showLyrics(context, controller);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.bedtime_outlined,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Таймер сна'),
                subtitle: controller.sleepActive
                    ? Text(
                        controller.sleepAtTrackEnd
                            ? 'После текущего трека'
                            : 'Остановится через '
                                  '${fmtDuration(controller.sleepRemaining ?? Duration.zero)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: SpColor.green,
                        ),
                      )
                    : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showSleepTimerSheet(context, controller);
                },
              ),
              if (Platform.isAndroid && controller.equalizer != null)
                ListTile(
                  leading: const Icon(
                    Icons.equalizer,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text('Эквалайзер'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    showEqualizer(context, controller);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showVolume(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: SpColor.cardHover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (sheetContext) => SafeArea(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text(
                      'Громкость',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${(controller.volume * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 13,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      controller.volume == 0
                          ? Icons.volume_off
                          : Icons.volume_down,
                      size: 22,
                      color: SpColor.textSecondary,
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: spSliderTheme(
                          active: SpColor.green,
                          trackHeight: 4,
                        ),
                        child: Slider(
                          value: controller.volume,
                          onChanged: controller.setVolume,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.volume_up,
                      size: 22,
                      color: SpColor.textSecondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Компактный бар в стиле большого плеера: круглая обложка, волновая
/// дорожка и белая кнопка play на подложке цвета обложки.
class _MiniBar extends StatelessWidget {
  const _MiniBar({
    required this.controller,
    required this.track,
    required this.liked,
    required this.showLike,
    required this.palette,
    required this.onOpen,
  });

  final PlayerController controller;
  final YmTrack track;
  final bool liked;
  final bool showLike;
  final TrackPalette palette;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tint = Color.lerp(palette.base, const Color(0xFF15171A), 0.35)!;
    final radius = BorderRadius.circular(22);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint, const Color(0xFF0C0D0F)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        boxShadow: [
          BoxShadow(
            color: palette.accent.withValues(alpha: 0.16),
            blurRadius: 22,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 8, 4, 8),
            child: Row(
              children: [
                _MiniCover(track: track, palette: palette),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        controller.error ??
                            (controller.loading ? 'Загрузка…' : track.artists),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: controller.error != null
                              ? const Color(0xFFFF6B6B)
                              : Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                      const SizedBox(height: 5),
                      _MiniProgress(
                        controller: controller,
                        track: track,
                        palette: palette,
                      ),
                    ],
                  ),
                ),
                if (showLike)
                  SpLikeButton(
                    liked: liked,
                    size: 36,
                    iconSize: 19,
                    onPressed: () => controller.toggleLike(track),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: SpPlayButton(
                    size: 40,
                    background: Colors.white,
                    foreground: SpColor.black,
                    playing: controller.playing,
                    loading: controller.loading,
                    onPressed: controller.toggle,
                  ),
                ),
                SpIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: 'Следующий',
                  iconSize: 22,
                  size: 36,
                  onPressed: () => controller.next(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Круглая обложка мини-бара — та же «пластинка», что и в большом плеере,
/// только маленькая и без рамки.
class _MiniCover extends StatelessWidget {
  const _MiniCover({
    required this.track,
    required this.palette,
    this.size = 46,
  });

  final YmTrack track;
  final TrackPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = track.coverUrl('200x200');
    final fallback = Container(
      width: size,
      height: size,
      color: const Color(0xFF1C1D20),
      child: Icon(
        Icons.music_note,
        size: size * 0.48,
        color: SpColor.textMuted,
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF141416),
        boxShadow: [
          BoxShadow(
            color: palette.accent.withValues(alpha: 0.34),
            blurRadius: 12,
          ),
        ],
      ),
      child: ClipOval(
        child: url.isEmpty
            ? fallback
            : Image.network(
                url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// Волновая перемотка и текущее время под названием трека.
class _MiniProgress extends StatelessWidget {
  const _MiniProgress({
    required this.controller,
    required this.track,
    required this.palette,
  });

  final PlayerController controller;
  final YmTrack track;
  final TrackPalette palette;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: controller.player.positionStream,
      builder: (context, snap) {
        final total = totalDuration(controller.player.duration, track.duration);
        final maxMs = total.inMilliseconds;
        final pos = snap.data ?? controller.player.position;
        final frac = maxMs <= 0
            ? 0.0
            : (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
        return Row(
          children: [
            Expanded(
              child: WaveformProgress(
                progress: frac,
                seed: track.id + track.title.hashCode,
                height: 15,
                barWidth: 2,
                gap: 2,
                restAlpha: 0.30,
                onSeek: (fraction) {
                  if (maxMs <= 0) return;
                  controller.seek(
                    Duration(milliseconds: (maxMs * fraction).round()),
                  );
                },
              ),
            ),
            const SizedBox(width: 7),
            Text(
              fmtDuration(pos),
              style: TextStyle(
                fontSize: 10.5,
                color: palette.glow.withValues(alpha: 0.80),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Считает палитру обложки один раз на трек и отдаёт её билдеру.
class _PaletteOf extends StatefulWidget {
  const _PaletteOf({required this.url, required this.builder});

  final String url;
  final Widget Function(TrackPalette palette) builder;

  @override
  State<_PaletteOf> createState() => _PaletteOfState();
}

class _PaletteOfState extends State<_PaletteOf> {
  TrackPalette _palette = TrackPalette.fallback;
  String _url = '';

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_PaletteOf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _sync();
  }

  void _sync() {
    final url = widget.url;
    if (url == _url) return;
    _url = url;
    final known = TrackPalette.cached(url);
    if (known != null) {
      _palette = known;
      return;
    }
    // Пока схема считается, показываем прежние цвета: бар не мигает.
    TrackPalette.of(url).then((palette) {
      if (!mounted || _url != url || palette == null) return;
      setState(() => _palette = palette);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_palette);
}

// --------------------------------------------------------------- progress UI

/// Волновая перемотка в широком баре: время слева/справа и та же дорожка,
/// что у большого плеера.
class _WideProgress extends StatelessWidget {
  const _WideProgress({
    required this.controller,
    required this.track,
    required this.palette,
  });

  final PlayerController controller;
  final YmTrack track;
  final TrackPalette palette;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: controller.player.positionStream,
      builder: (context, snap) {
        final total = totalDuration(controller.player.duration, track.duration);
        final maxMs = total.inMilliseconds;
        final pos = snap.data ?? controller.player.position;
        final frac = maxMs <= 0
            ? 0.0
            : (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
        final style = TextStyle(
          fontSize: 11,
          color: Colors.white.withValues(alpha: 0.62),
          fontFeatures: const [FontFeature.tabularFigures()],
        );
        return Row(
          children: [
            SizedBox(
              width: 42,
              child: Text(fmtDuration(pos), maxLines: 1, style: style),
            ),
            Expanded(
              child: WaveformProgress(
                progress: frac,
                seed: track.id + track.title.hashCode,
                height: 18,
                barWidth: 2,
                gap: 2,
                playedColor: palette.glow,
                restAlpha: 0.28,
                onSeek: (fraction) {
                  if (maxMs <= 0) return;
                  controller.seek(
                    Duration(milliseconds: (maxMs * fraction).round()),
                  );
                },
              ),
            ),
            SizedBox(
              width: 42,
              child: Text(
                fmtDuration(total),
                maxLines: 1,
                textAlign: TextAlign.right,
                style: style,
              ),
            ),
          ],
        );
      },
    );
  }
}
