import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/app_fullscreen.dart';
import '../core/audio_visualizer.dart';
import '../core/diag.dart';
import '../core/models.dart';
import '../core/player_style.dart';
import '../core/rhythm_state.dart';
import '../core/track_palette.dart';
import 'artist_screen.dart';
import 'discord_sheet.dart';
import 'equalizer_sheet.dart';
import 'light_show.dart';
import 'lyrics_sheet.dart';
import 'player_controller.dart';
import 'player_style_sheet.dart';
import 'playlist_picker.dart';
import 'queue_sheet.dart';
import 'similar_screen.dart';
import 'sleep_timer_sheet.dart';
import 'theme.dart';
import 'widgets/waveform_progress.dart';

const Color _panelColor = Color(0xFF08090A);

/// Полупрозрачная заливка нижней панели: сквозь неё виден реактивный фон,
/// который переливается под музыку.
///
/// Размытия здесь нет намеренно: `BackdropFilter` поверх анимированного фона
/// заставляет GPU пересчитывать blur каждый кадр. Панель и без него почти
/// непрозрачная, а на телефонах и слабых ПК разница незаметна — зато кадры
/// перестают проваливаться.
const Color _panelTop = Color(0xD908090A);
const Color _panelBottom = Color(0xF208090A);

Future<void> showFullPlayer(BuildContext context, PlayerController controller) {
  // Отдельный непрозрачный маршрут, а не bottom sheet: так Flutter
  // отключает анимации и перерисовку экрана под плеером. Иначе главная
  // продолжает крутить свои «волны» за спиной, и оба экрана рисуются
  // одновременно — на телефоне это заметные просадки кадров.
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (routeContext, animation, secondaryAnimation) {
        // useSafeArea: false в старой шторке снимал верхний отступ, поэтому
        // восстанавливаем системные padding прямо из view.
        final media = MediaQuery.of(routeContext);
        final system = MediaQueryData.fromView(View.of(routeContext));
        return MediaQuery(
          data: media.copyWith(
            padding: system.padding,
            viewPadding: system.viewPadding,
          ),
          child: FullPlayer(controller: controller),
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class FullPlayer extends StatefulWidget {
  const FullPlayer({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<FullPlayer> createState() => _FullPlayerState();
}

class _FullPlayerState extends State<FullPlayer> {
  PlayerController get controller => widget.controller;

  /// Один источник «пульса» и для фона, и для обложки.
  final ValueNotifier<RhythmState> _glow = ValueNotifier<RhythmState>(
    const RhythmState(
      bass: 0,
      mid: 0,
      high: 0,
      level: 0,
      beat: 0,
      previousBeat: 0,
      phase: 0,
      live: false,
    ),
  );

  TrackPalette _palette = TrackPalette.fallback;
  String _paletteKey = '';

  /// Полноэкранная светомузыка вместо обычного плеера.
  bool _immersive = false;
  final FocusNode _keys = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncPalette);
    _syncPalette();
    // Клавиши F11/Esc должны работать сразу после открытия плеера, даже
    // если фокус остался на кнопке главной страницы.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keys.requestFocus();
    });
  }

  @override
  void dispose() {
    if (AppFullscreen.isHeld) unawaited(AppFullscreen.exit());
    widget.controller.removeListener(_syncPalette);
    _keys.dispose();
    _glow.dispose();
    super.dispose();
  }

  Future<void> _setImmersive(bool value) async {
    if (_immersive == value) return;
    setState(() => _immersive = value);
    if (value) {
      await AppFullscreen.enter();
      if (mounted) _keys.requestFocus();
    } else {
      await AppFullscreen.exit();
      if (mounted) _keys.requestFocus();
    }
    await diagLog('FULLSCREEN ${value ? 'enter' : 'exit'}');
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape ||
        event.logicalKey == LogicalKeyboardKey.f11) {
      unawaited(_setImmersive(!_immersive));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Подбирает цвета фона под обложку текущего трека.
  void _syncPalette() {
    final track = widget.controller.current;
    final key = track?.trackId ?? '';
    if (key == _paletteKey) return;
    _paletteKey = key;
    final url = track?.coverUrl('400x400') ?? '';
    final known = TrackPalette.cached(url);
    if (known != null) {
      _palette = known;
      unawaited(diagLog('PALETTE_CACHED key=$key'));
      return;
    }
    if (url.isEmpty) {
      _palette = TrackPalette.fallback;
      unawaited(diagLog('PALETTE_FALLBACK key=$key empty_url'));
      return;
    }
    // Пока новая обложка разбирается, оставляем прежние цвета: так фон
    // не мигает и не прыгает в «нейтральный» между треками.
    unawaited(diagLog('PALETTE_LOAD key=$key url=$url'));
    unawaited(
      TrackPalette.of(url).then((p) {
        if (!mounted) {
          unawaited(diagLog('PALETTE_SKIP unmounted key=$key'));
          return;
        }
        if (p == null) {
          unawaited(diagLog('PALETTE_FAILED key=$key'));
          return;
        }
        if (_paletteKey != key) {
          unawaited(diagLog('PALETTE_SKIP stale key=$key now=$_paletteKey'));
          return;
        }
        setState(() => _palette = p);
        unawaited(diagLog('PALETTE_APPLIED key=$key'));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final track = controller.current;
        if (track == null) {
          return const Scaffold(
            backgroundColor: _panelColor,
            body: Center(child: Text('Ничего не играет')),
          );
        }
        final style = controller.playerStyle;
        return TweenAnimationBuilder<TrackPalette>(
          tween: _PaletteTween(begin: _palette, end: _palette),
          duration: const Duration(milliseconds: 620),
          curve: Curves.easeOutCubic,
          builder: (context, raw, _) {
            // Акцент пользователя накладывается поверх палитры обложки:
            // фон, свечения и кнопки остаются «своими», но в выбранном цвете.
            final palette = style.tint(raw);
            final backdrop = _ReactiveBackdrop(
              controller: controller,
              track: track,
              glow: _glow,
              palette: palette,
              style: style,
              visible: !_immersive,
            );
            // В светомузыке обычные панели спрятаны: остаётся только свет
            // и минимальное управление. Фон всё равно живёт — он и готовит
            // общий для обеих сцен поток ритма.
            if (_immersive) {
              return Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    backdrop,
                    LightShow(
                      controller: controller,
                      track: track,
                      glow: _glow,
                      palette: palette,
                      onExit: () => unawaited(_setImmersive(false)),
                    ),
                  ],
                ),
              );
            }
            return Scaffold(
              backgroundColor: _panelColor,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  backdrop,
                  SafeArea(
                    bottom: false,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final wide = box.maxWidth >= 760;
                        return wide
                            ? _wideLayout(context, track, palette, style)
                            : _phoneLayout(context, track, box, palette, style);
                      },
                    ),
                  ),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 4,
                    right: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (AppFullscreen.desktop)
                          SpIconButton(
                            icon: Icons.fullscreen_rounded,
                            tooltip: 'Светомузыка на весь экран (F11)',
                            iconSize: 24,
                            color: Colors.white.withValues(alpha: 0.62),
                            onPressed: () => unawaited(_setImmersive(true)),
                          ),
                        SpIconButton(
                          icon: Icons.more_horiz,
                          tooltip: 'Ещё',
                          iconSize: 24,
                          color: Colors.white.withValues(alpha: 0.62),
                          onPressed: () => _showMenu(context, track),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
      ),
    );
  }

  Widget _phoneLayout(
    BuildContext context,
    YmTrack track,
    BoxConstraints box,
    TrackPalette palette,
    PlayerStyle style,
  ) {
    final safe = MediaQuery.paddingOf(context);
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: safe.top + 4),
            child: LayoutBuilder(
              builder: (context, topBox) {
                final cover = math.min(
                  box.maxWidth * 0.70,
                  math.max(96.0, topBox.maxHeight - 90),
                );
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _BigCover(
                      controller: controller,
                      track: track,
                      size: cover,
                      glow: _glow,
                      palette: palette,
                      style: style,
                    ),
                    const SizedBox(height: 18),
                    _LikeOrb(
                      liked: controller.isLiked(track),
                      onPressed: () => controller.toggleLike(track),
                    ),
                    const SizedBox(height: 4),
                  ],
                );
              },
            ),
          ),
        ),
        _PanelShell(
          bottomInset: safe.bottom,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: _panelContent(context, track),
          ),
        ),
      ],
    );
  }

  Widget _wideLayout(
    BuildContext context,
    YmTrack track,
    TrackPalette palette,
    PlayerStyle style,
  ) {
    final size = MediaQuery.sizeOf(context);
    final cover = math.min(size.height * 0.52, 400.0);
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BigCover(
                  controller: controller,
                  track: track,
                  size: cover,
                  glow: _glow,
                  palette: palette,
                  style: style,
                ),
                const SizedBox(height: 24),
                _LikeOrb(
                  liked: controller.isLiked(track),
                  onPressed: () => controller.toggleLike(track),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 5,
          child: _PanelGlass(
            padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: _panelContent(context, track),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _panelContent(BuildContext context, YmTrack track) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          track.title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: track.primaryArtist == null
              ? null
              : () {
                  openArtist(
                    context,
                    api: controller.api,
                    player: controller,
                    artist: track.primaryArtist,
                  );
                },
          child: Text(
            track.artists,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14.5,
              color: Color(0xFFA7A7A7),
              letterSpacing: 0.1,
            ),
          ),
        ),
        if (controller.error != null) ...[
          const SizedBox(height: 8),
          Text(
            controller.error!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFFFF6B6B)),
          ),
        ],
        const SizedBox(height: 16),
        _progress(track),
        const SizedBox(height: 16),
        _controls(),
        const SizedBox(height: 10),
        _volume(context),
        const SizedBox(height: 2),
        _collapseHint(context),
      ],
    );
  }

  Widget _progress(YmTrack track) {
    return StreamBuilder<Duration>(
      stream: controller.player.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? controller.player.position;
        final total = totalDuration(controller.player.duration, track.duration);
        final maxMs = total.inMilliseconds;
        final progress = maxMs <= 0
            ? 0.0
            : (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
        return Row(
          children: [
            SizedBox(
              width: 38,
              child: Text(
                fmtDuration(pos),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFFB4B4B4),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: WaveformProgress(
                progress: progress,
                seed: track.id + track.title.hashCode,
                height: 28,
                playedColor:
                    controller.playerStyle.accentColor ?? SpColor.greenBright,
                onSeek: (fraction) {
                  if (maxMs <= 0) return;
                  controller.seek(
                    Duration(milliseconds: (maxMs * fraction).round()),
                  );
                },
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 38,
              child: Text(
                fmtDuration(total),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFFB4B4B4),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _controls() {
    final repeatIcon = controller.repeatMode == PlayerRepeatMode.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded;
    final repeatActive = controller.repeatMode != PlayerRepeatMode.off;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _SoftIconButton(
          icon: repeatIcon,
          tooltip: controller.repeatMode == PlayerRepeatMode.one
              ? 'Повтор трека'
              : controller.repeatMode == PlayerRepeatMode.all
              ? 'Повтор очереди'
              : 'Повтор выключен',
          active: repeatActive,
          onPressed: controller.cycleRepeat,
        ),
        _CircleButton(
          icon: Icons.skip_previous_rounded,
          tooltip: 'Предыдущий',
          size: 40,
          iconSize: 20,
          onPressed: controller.prev,
        ),
        SpPlayButton(
          size: 60,
          background: Colors.white,
          foreground: const Color(0xFF101010),
          playing: controller.playing,
          loading: controller.loading,
          onPressed: controller.toggle,
          tooltip: controller.playing ? 'Пауза' : 'Слушать',
        ),
        _CircleButton(
          icon: Icons.skip_next_rounded,
          tooltip: 'Следующий',
          size: 40,
          iconSize: 20,
          onPressed: () => controller.next(),
        ),
        _SoftIconButton(
          icon: Icons.shuffle_rounded,
          tooltip: 'Перемешать',
          active: controller.shuffle,
          onPressed: controller.toggleShuffle,
        ),
      ],
    );
  }

  Widget _volume(BuildContext context) {
    final canEq = Platform.isAndroid && controller.equalizer != null;
    return Row(
      children: [
        _SoftIconButton(
          icon: Icons.bedtime_outlined,
          tooltip: 'Таймер сна',
          iconSize: 18,
          size: 34,
          active: controller.sleepActive,
          onPressed: () => showSleepTimerSheet(context, controller),
        ),
        const SizedBox(width: 2),
        _SoftIconButton(
          icon: Icons.settings_outlined,
          tooltip: canEq ? 'Эквалайзер' : 'Ещё',
          iconSize: 19,
          size: 34,
          onPressed: canEq
              ? () => showEqualizer(context, controller)
              : () => _showMenu(context, controller.current!),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: SliderTheme(
            data: spSliderTheme(
              trackHeight: 4,
              thumbRadius: 6,
              inactive: const Color(0xFF575757),
            ),
            child: Slider(
              value: controller.volume.clamp(0.0, 1.0),
              onChanged: controller.setVolume,
            ),
          ),
        ),
        const SizedBox(width: 2),
        _SoftIconButton(
          icon: controller.volume == 0
              ? Icons.volume_off_rounded
              : controller.volume < 0.5
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
          tooltip: controller.volume == 0 ? 'Включить звук' : 'Выключить звук',
          iconSize: 19,
          size: 34,
          onPressed: controller.toggleMute,
        ),
      ],
    );
  }

  Widget _collapseHint(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).pop(),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Colors.white.withValues(alpha: 0.42),
            ),
            Text(
              'СВЕРНУТЬ',
              style: TextStyle(
                fontSize: 8.5,
                letterSpacing: 1.6,
                color: Colors.white.withValues(alpha: 0.32),
              ),
            ),
          ],
        ),
      ),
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
                  Icons.playlist_add,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Добавить в плейлист'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showAddToPlaylist(
                    context,
                    api: controller.api,
                    uid: controller.uid,
                    player: controller,
                    track: track,
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.auto_awesome,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Похожие треки'),
                onTap: () {
                  final navigator = Navigator.of(sheetContext);
                  navigator.pop();
                  navigator.push(
                    similarTracksRoute(
                      api: controller.api,
                      player: controller,
                      track: track,
                    ),
                  );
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
                  Icons.palette_outlined,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Оформление плеера'),
                subtitle: const Text(
                  'Обложка, цвета и фон',
                  style: TextStyle(fontSize: 11.5, color: SpColor.textMuted),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showPlayerStyleSheet(context, controller);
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
              if (Platform.isWindows)
                ListTile(
                  leading: const Icon(
                    Icons.forum_outlined,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text('Discord'),
                  subtitle: Text(
                    controller.discordEnabled
                        ? 'Статус «слушает …» включён'
                        : 'Показывать трек в статусе',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: SpColor.textMuted,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    showDiscordSheet(context, controller);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Круглая кнопка лайка без подписи — как в макете.
class _LikeOrb extends StatelessWidget {
  const _LikeOrb({required this.liked, required this.onPressed});

  final bool liked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.5),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 58,
          height: 58,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: Tween(begin: 0.72, end: 1.0).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
              ),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(
              liked ? Icons.favorite : Icons.favorite_border_rounded,
              key: ValueKey(liked),
              size: 27,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onPressed,
    required this.size,
    required this.iconSize,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: Colors.white.withValues(alpha: 0.075),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: iconSize, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _SoftIconButton extends StatelessWidget {
  const _SoftIconButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.iconSize = 20,
    this.active = false,
    this.size = 40,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double iconSize;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: SizedBox(
        width: size,
        height: size,
        child: IconButton(
          padding: EdgeInsets.zero,
          splashRadius: size / 2,
          onPressed: onPressed,
          icon: Icon(
            icon,
            size: iconSize,
            color: active
                ? SpColor.greenBright
                : Colors.white.withValues(alpha: 0.78),
          ),
        ),
      ),
    );
  }
}

/// Нижняя панель с дугой сверху, как в макете.
class _PanelShell extends StatelessWidget {
  const _PanelShell({required this.child, required this.bottomInset});

  final Widget child;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: _ArcTopClipper(),
      child: _PanelGlass(
        child: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(child: CustomPaint(painter: _EdgeTrim())),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(56, 54, 56, 8 + bottomInset),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// «Стеклянная» подложка панели: затемнение, сквозь которое продолжает
/// переливаться реактивный фон. Без BackdropFilter — он слишком дорог.
class _PanelGlass extends StatelessWidget {
  const _PanelGlass({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_panelTop, _panelBottom],
        ),
      ),
      child: child,
    );
  }
}

/// Тонкие светящиеся линии у краёв панели — как в макете.
class _EdgeTrim extends CustomPainter {
  const _EdgeTrim();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height < 160) return;
    final top = 78.0;
    final bottom = size.height - 42;
    final rect = Rect.fromLTRB(0, top, size.width, bottom);
    final paint = Paint()
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0x00000000),
          const Color(0xFF4FA86B).withValues(alpha: 0.55),
          const Color(0x00000000),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawLine(Offset(30, top), Offset(30, bottom), paint);
    canvas.drawLine(
      Offset(size.width - 30, top),
      Offset(size.width - 30, bottom),
      paint,
    );
  }

  @override
  bool shouldRepaint(_EdgeTrim oldDelegate) => false;
}

class _ArcTopClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final curve = math.min(24.0, size.height * 0.09);
    return Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(size.width / 2, curve * 1.9, size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_ArcTopClipper oldClipper) => false;
}

/// Большая обложка-«пластинка»: круглая, мягко светится в цвете обложки,
/// пульсирует в такт музыке и листается свайпом влево/вправо.
class _BigCover extends StatefulWidget {
  const _BigCover({
    required this.controller,
    required this.track,
    required this.size,
    required this.glow,
    required this.palette,
    required this.style,
  });

  final PlayerController controller;
  final YmTrack track;
  final double size;
  final ValueListenable<RhythmState> glow;
  final TrackPalette palette;
  final PlayerStyle style;

  @override
  State<_BigCover> createState() => _BigCoverState();
}

class _BigCoverState extends State<_BigCover>
    with SingleTickerProviderStateMixin {
  double _dx = 0;
  bool _swiped = false;

  /// Один оборот за 18 секунд — как у настоящей пластинки на 33 об/мин
  /// чуть медленнее, зато картинка не «рябит» и не утомляет.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncSpin);
    _syncSpin();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncSpin);
    _spin.dispose();
    super.dispose();
  }

  /// Пластинка крутится, только пока играет музыка: на паузе замирает,
  /// при возобновлении продолжает с того же места.
  void _syncSpin() {
    if (!mounted) return;
    if (widget.controller.playing) {
      if (!_spin.isAnimating) _spin.repeat();
    } else if (_spin.isAnimating) {
      _spin.stop();
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _swiped = true;
    setState(() {
      _dx = (_dx + details.delta.dx).clamp(-160.0, 160.0);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dx;
    final width = widget.size;
    final threshold = width * 0.22;
    final fast = velocity.abs() > 700;
    final offset = _dx;
    setState(() {
      _dx = 0;
    });
    if (offset <= -threshold || (fast && velocity < 0)) {
      widget.controller.next();
    } else if (offset >= threshold || (fast && velocity > 0)) {
      widget.controller.prev();
    }
    _swiped = false;
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final size = widget.size;
    final style = widget.style;
    final url = track.coverUrl('700x700');
    final fallback = Container(
      decoration: BoxDecoration(
        shape: style.coverShape == CoverShape.circle
            ? BoxShape.circle
            : BoxShape.rectangle,
        borderRadius: coverShapeRadius(style.coverShape, size),
        gradient: const LinearGradient(
          colors: [Color(0xFF2A2444), Color(0xFF17131F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Center(
        child: Icon(Icons.music_note, size: 84, color: SpColor.textMuted),
      ),
    );
    final angle = (_dx / size).clamp(-0.35, 0.35);
    final art = ClipPath(
      clipper: _CoverClipper(style.coverShape, size),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.94, end: 1.0).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey(track.trackId),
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
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: () {
        setState(() => _dx = 0);
        _swiped = false;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: AnimatedContainer(
          duration: _swiped ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..translateByDouble(_dx, 0.0, 0.0, 1.0)
            ..rotateZ(angle * 0.05),
          child: AnimatedBuilder(
            animation: widget.glow,
            builder: (context, child) {
              final s = widget.glow.value;
              final beat = s.live ? s.beat.clamp(0.0, 1.0) : 0.0;
              final level = s.live ? s.level.clamp(0.0, 1.0) : 0.0;
              // Главный герой — удар: он и раздувает пластинку, и зажигает
              // свечение вокруг неё. Уровень лишь чуть поддерживает ореол.
              final pulse = (math.pow(beat, 0.72) * 0.94 + level * 0.06)
                  .clamp(0.0, 1.0)
                  .toDouble();
              // «Сила пульсации» из настроек: 0 — обложка стоит на месте,
              // 1 — обычная реакция на удар.
              final strength = style.pulse;
              final bounce = pulse * strength;
              final accent = widget.palette.accent;
              // Обводки нет: обложка — просто пластинка (или карточка),
              // а ритм читается по её размеру и мягкому свечению вокруг.
              return Transform.scale(
                scale: 1 + 0.055 * bounce,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: style.coverShape == CoverShape.circle
                        ? BoxShape.circle
                        : BoxShape.rectangle,
                    borderRadius: coverShapeRadius(style.coverShape, size),
                    color: const Color(0xFF0B0B0C),
                    // Тень пульсирует вместе с басом, но с умеренным blur:
                    // на каждом кадре размытие большого круга стоит дорого,
                    // а визуально разница почти незаметна.
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.20 + 0.46 * bounce),
                        blurRadius: 22 + 38 * bounce,
                        spreadRadius: 1 + 4 * bounce,
                      ),
                      const BoxShadow(
                        color: Color(0x8C000000),
                        blurRadius: 28,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: child,
                ),
              );
            },
            // Узкий тёмный зазор, чтобы обложка читалась как пластинка,
            // но не «тонула» в толстой рамке. Вращение идёт отдельным слоем:
            // текстура обложки не перерисовывается.
            child: Padding(
              padding: EdgeInsets.all(size * 0.018),
              child: ClipPath(
                clipper: _CoverClipper(style.coverShape, size),
                child: RepaintBoundary(
                  child: style.coverSpin
                      ? RotationTransition(turns: _spin, child: art)
                      : art,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Адаптивная огибающая одной частотной полосы.
///
/// Системный Visualizer отдаёт сжатые значения: тихий трек живёт в
/// 0.05…0.25, громкий — в 0.3…0.9. Жёсткая нормировка «от минимума до
/// максимума» сделала бы тихую музыку такой же яркой, как громкую, поэтому
/// потолок держим не ниже [_minSpan]: тихое остаётся тихим, а громкое
/// доходит до единицы.
class _BandEnvelope {
  static const double _minSpan = 0.42;

  double _floor = 0.02;
  double _peak = 0.20;
  double _value = 0;

  double get value => _value;

  double update(double raw, double dt) {
    if (raw.isNaN || raw.isInfinite) return _value;
    final r = raw.clamp(0.0, 1.0);
    final step = dt.clamp(0.008, 0.2);

    // Пол полосы: вниз падает быстро (тишина видна сразу), вверх ползёт
    // очень медленно — иначе длинный громкий припев «съел» бы динамику.
    if (r < _floor) {
      _floor += (r - _floor) * (1 - math.exp(-step / 0.22));
    } else {
      _floor = math.min(_floor + 0.006 * step, _peak * 0.85);
    }
    // Пик подхватывает удар мгновенно и плавно сползает, когда стихло.
    final peakK = math.exp(-step / (r > _peak ? 0.10 : 2.6));
    _peak = r > _peak ? r : _peak + (r - _peak) * (1 - peakK);

    final span = math.max(_minSpan, _peak - _floor);
    var v = (r - _floor) / span;
    if (v <= 0.05) {
      _value = 0;
      return 0;
    }
    v = (v - 0.05) / 0.95;
    // Мягкая кривая: удары читаются, но шум не дёргается.
    _value = math.pow(v.clamp(0.0, 1.0), 0.86).toDouble().clamp(0.0, 1.0);
    return _value;
  }
}

/// Плавный переход между палитрами двух обложек.
class _PaletteTween extends Tween<TrackPalette> {
  _PaletteTween({super.begin, super.end});

  @override
  TrackPalette lerp(double t) {
    final a = begin!;
    final b = end!;
    return TrackPalette(
      base: Color.lerp(a.base, b.base, t)!,
      accent: Color.lerp(a.accent, b.accent, t)!,
      accentAlt: Color.lerp(a.accentAlt, b.accentAlt, t)!,
      deep: Color.lerp(a.deep, b.deep, t)!,
      glow: Color.lerp(a.glow, b.glow, t)!,
    );
  }
}

/// Фон плеера: глубокий градиент в цветах обложки, который дышит вместе
/// с музыкой.
///
/// Спектр снимается системным Visualizer с аудиосессии плеера, поэтому
/// яркость, размер пятен и кольца следуют реальным басовым ударам, а не
/// таймеру. Если платформа не умеет отдавать спектр, фон остаётся спокойным.
class _ReactiveBackdrop extends StatefulWidget {
  const _ReactiveBackdrop({
    required this.controller,
    required this.track,
    required this.glow,
    required this.palette,
    required this.style,
    this.visible = true,
  });

  final PlayerController controller;
  final YmTrack track;
  final ValueNotifier<RhythmState> glow;
  final TrackPalette palette;
  final PlayerStyle style;

  /// В светомузыке фон спрятан за непрозрачным слоем, но тикер должен
  /// продолжать готовить ритм. Поэтому отключаем только отрисовку.
  final bool visible;

  @override
  State<_ReactiveBackdrop> createState() => _ReactiveBackdropState();
}

class _ReactiveBackdropState extends State<_ReactiveBackdrop>
    with SingleTickerProviderStateMixin {
  final AudioVisualizer _visualizer = AudioVisualizer.instance;

  ValueNotifier<RhythmState> get _glow => widget.glow;

  late final Ticker _ticker;
  StreamSubscription<AudioLevels>? _levels;
  StreamSubscription<int?>? _session;
  Duration _lastElapsed = Duration.zero;

  double _rawBass = 0;
  double _rawMid = 0;
  double _rawHigh = 0;
  double _rawLevel = 0;
  int _beatsSeen = 0;
  double _bass = 0;
  double _mid = 0;
  double _high = 0;
  double _level = 0;
  double _beat = 0;
  double _previousBeat = 0;
  double _bassAverage = 0.12;
  double _previousBassRaw = 0;
  bool _attack = false;
  double _phase = 0;
  double _idle = 0;
  double _silentFor = 0;
  double _sinceBeat = 10;
  double _sinceGlow = 0;
  bool _live = false;
  bool _wasLive = false;
  bool _beatFlash = false;
  DateTime _lastAudioBeat = DateTime.fromMillisecondsSinceEpoch(0);
  bool _started = false;
  bool _attaching = false;
  int _attachTries = 0;
  int? _sessionId;
  double _sinceAttach = 0;
  double _stalledFor = 0;
  int _frames = 0;
  RhythmState? _surface;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLiveLog = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastLevelAt;

  /// Автоматический «лёгкий режим»: если кадры стабильно не укладываются
  /// в бюджет, фон переходит на 15 Гц и упрощённую отрисовку. Так слабые
  /// телефоны не превращают плеер в слайд-шоу, а сильные видят всё.
  bool _lowPower = false;
  int _slowFrames = 0;

  // Адаптивные огибающие: системный Visualizer отдаёт сжатые значения,
  // поэтому каждый диапазон раскладываем от его тихого пола до пика.
  final _BandEnvelope _bassEnv = _BandEnvelope();
  final _BandEnvelope _midEnv = _BandEnvelope();
  final _BandEnvelope _highEnv = _BandEnvelope();
  final _BandEnvelope _levelEnv = _BandEnvelope();

  @override
  void initState() {
    super.initState();
    _levels = _visualizer.levels.listen(_onFrame);
    _session = widget.controller.player.androidAudioSessionIdStream.listen(
      _attach,
    );
    _attach(widget.controller.player.androidAudioSessionId);
    _ticker = createTicker(_tick)..start();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    if (timings.isEmpty || _lowPower) return;
    var total = Duration.zero;
    for (final timing in timings) {
      total += timing.totalSpan;
    }
    final avgMs = total.inMicroseconds / timings.length / 1000.0;
    if (avgMs > 23) {
      _slowFrames++;
    } else if (avgMs < 17) {
      _slowFrames = 0;
    }
    if (_slowFrames >= 3 && mounted) {
      _slowFrames = 0;
      setState(() => _lowPower = true);
      unawaited(
        diagLog('BACKDROP_LOW_POWER avg=${avgMs.toStringAsFixed(1)}ms'),
      );
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    }
  }

  Future<void> _attach(int? sessionId, {bool restart = false}) async {
    final android = Platform.isAndroid;
    final windows = Platform.isWindows;
    if (!android && !windows) return;
    if (android && (sessionId == null || sessionId <= 0)) return;
    final changed = _sessionId != sessionId;
    _sessionId = sessionId;
    if (changed) {
      _attachTries = 0;
      _stalledFor = 0;
    }
    if (_attaching) return;
    if (restart && _started) {
      await _visualizer.stop();
      _started = false;
    }
    if (_started && changed) {
      await _visualizer.stop();
      _started = false;
      _attachTries = 0;
    }
    if (_started && !changed) return;
    if (_attachTries >= 4) return;
    _attaching = true;
    _attachTries++;
    unawaited(
      diagLog(
        'VIS_ATTACH id=$sessionId try=$_attachTries restart=$restart '
        'changed=$changed',
      ),
    );
    final ok = await _visualizer.start(sessionId ?? 0);
    _attaching = false;
    _started = ok;
    _sinceAttach = 0;
    _stalledFor = 0;
    unawaited(diagLog('VIS_ATTACHED ok=$ok id=$sessionId'));
  }

  void _onFrame(AudioLevels frame) {
    if (frame.error != null) {
      _live = false;
      unawaited(diagLog('VIS_FRAME_ERROR ${frame.error}'));
      return;
    }
    _frames++;
    if (_frames <= 3 || _frames % 200 == 0) {
      unawaited(
        diagLog(
          'VIS_RAW n=$_frames bass=${frame.bass.toStringAsFixed(3)} '
          'mid=${frame.mid.toStringAsFixed(3)} '
          'high=${frame.high.toStringAsFixed(3)} '
          'level=${frame.level.toStringAsFixed(3)}',
        ),
      );
    }
    final now = DateTime.now();
    _lastFrame = now;
    _stalledFor = 0;
    final last = _lastLevelAt;
    _lastLevelAt = now;
    final dt = last == null
        ? 0.05
        : (now.difference(last).inMicroseconds / 1000000.0).clamp(0.01, 0.12);

    // Каждый диапазон нормализуем отдельно: тихое место даёт почти ноль,
    // громкий бас — полную единицу.
    final bass = _bassEnv.update(frame.bass, dt);
    final mid = _midEnv.update(frame.mid, dt);
    final high = _highEnv.update(frame.high, dt);
    final level = _levelEnv.update(frame.level, dt);

    // Удар приходит уже найденным в аудиопотоке: вспыхиваем сразу, без
    // ожидания сглаживания. Это и даёт попадание «в такт».
    if (frame.beat > 0.15 && widget.controller.playing) {
      final punch = frame.beat.clamp(0.30, 1.0);
      _lastAudioBeat = now;
      _beatsSeen++;
      _previousBeat = _beat;
      if (punch > _beat) _beat = punch;
      _sinceBeat = 0;
      _beatFlash = true;
      _silentFor = 0;
      _live = true;
    }

    // Резкий скачок баса — это удар: используем его как триггер вспышки.
    if (bass - _previousBassRaw > 0.055) _attack = true;
    _previousBassRaw = bass;
    _rawBass = bass;
    _rawMid = mid;
    _rawHigh = high;
    _rawLevel = level;
  }

  double _approach(double current, double target, double dt, double rise) {
    final time = target > current ? rise : 0.22;
    final k = 1 - math.exp(-dt / time);
    return current + (target - current) * k;
  }

  void _tick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
            0.0,
            0.05,
          );
    _lastElapsed = elapsed;
    final playing = widget.controller.playing;

    if (!playing) {
      // Пауза: спектр больше не приходит, поэтому гасим пятна и
      // останавливаем анимацию — фон замирает вместе с музыкой.
      _rawBass = 0;
      _rawMid = 0;
      _rawHigh = 0;
      _rawLevel = 0;
      _live = false;
      _silentFor = 0;
    } else {
      if (DateTime.now().difference(_lastFrame).inMilliseconds > 1200) {
        _silentFor += dt;
        if (_silentFor > 1.6) _live = false;
      } else if (_rawLevel > 0.004) {
        _silentFor = 0;
        _live = true;
      }

      // ExoPlayer иногда пересоздаёт аудиосессию (переход на следующий
      // трек, смена кодека). В этом случае старый Visualizer замолкает,
      // поэтому сверяем актуальный id и при необходимости переподключаемся.
      // На Windows сессии нет — там звук берётся из системного микса.
      if (Platform.isAndroid && !_attaching) {
        final liveSession = widget.controller.player.androidAudioSessionId;
        if (liveSession != null &&
            liveSession > 0 &&
            liveSession != _sessionId) {
          unawaited(_attach(liveSession));
        }
      }

      // Если сессия «жива», но кадры перестали приходить, перезапускаем
      // захват. На части устройств Visualizer отваливается после смены
      // трека и без этого замирает навсегда.
      if (_started && !_attaching && _sessionId != null) {
        if (DateTime.now().difference(_lastFrame).inMilliseconds > 1500) {
          _stalledFor += dt;
          if (_stalledFor > 3.5) {
            _stalledFor = 0;
            unawaited(_attach(_sessionId, restart: true));
          }
        } else {
          _stalledFor = 0;
        }
      }

      if (!_started && !_attaching) {
        _sinceAttach += dt;
        if (_sinceAttach > 3 && _sessionId != null) {
          _sinceAttach = 0;
          _attach(_sessionId);
        }
      }
    }

    // Громкость системы тоже участвует в импульсе: тише звук — меньше
    // движение, громче — заметнее. Visualizer при этом снимает AS_PLAYED.
    final vol = widget.controller.volume.clamp(0.0, 1.0);
    final gain = 0.35 + 0.65 * vol;
    final targetBass = _rawBass * gain;
    final targetMid = _rawMid * gain;
    final targetHigh = _rawHigh * gain;
    final targetLevel = _rawLevel * gain;

    _bass = _approach(_bass, targetBass, dt, 0.035);
    _mid = _approach(_mid, targetMid, dt, 0.05);
    _high = _approach(_high, targetHigh, dt, 0.05);
    _level = _approach(_level, targetLevel, dt, 0.055);
    _bassAverage += (_rawBass - _bassAverage) * math.min(1.0, dt / 0.45);
    _sinceBeat += dt;

    // Пока удары приходят из аудиопотока, свою (более грубую) детекцию
    // не включаем — иначе появляются лишние вспышки не в такт.
    final audioBeatFresh =
        DateTime.now().difference(_lastAudioBeat).inMilliseconds < 700;
    if (playing &&
        _live &&
        !audioBeatFresh &&
        _sinceBeat > 0.16 &&
        (_attack || (_rawBass > 0.28 && _rawBass > _bassAverage * 1.15))) {
      _previousBeat = _beat;
      // Сила вспышки зависит от громкости баса: тихий удар — маленький.
      _beat = (0.30 + 0.70 * _bass).clamp(0.0, 1.0);
      _sinceBeat = 0;
    }
    _attack = false;

    // Быстрый спад: вспышка живёт ~150 мс, поэтому пульсация читается
    // как удар, а не как плавное «дыхание» фона.
    final decay = math.exp(-dt * 6.2);
    _beat *= decay;
    _previousBeat *= decay;

    _phase += dt * (playing ? 0.05 + _level * 0.30 + _mid * 0.18 : 0);
    if (playing && !_live) _idle += dt * 0.25;
    if (_phase > 100) _phase -= 100;

    final surface = _live
        ? RhythmState(
            bass: _bass,
            mid: _mid,
            high: _high,
            level: _level,
            beat: _beat,
            previousBeat: _previousBeat,
            phase: _phase,
            live: true,
          )
        : RhythmState(
            bass: 0.06 + 0.03 * math.sin(_idle),
            mid: 0.05,
            high: 0.04,
            level: 0.06 + 0.03 * math.sin(_idle * 1.3),
            beat: 0,
            previousBeat: 0,
            phase: _phase,
            live: false,
          );

    if (_live != _wasLive) {
      _wasLive = _live;
      unawaited(
        diagLog(
          'VISUALIZER_LIVE live=$_live level=${_level.toStringAsFixed(3)} '
          'bass=${_bass.toStringAsFixed(3)} mid=${_mid.toStringAsFixed(3)}',
        ),
      );
    }
    final now = DateTime.now();
    if (playing &&
        _live &&
        now.difference(_lastLiveLog).inMilliseconds > 2500) {
      _lastLiveLog = now;
      unawaited(
        diagLog(
          'VISUALIZER_LEVEL level=${_rawLevel.toStringAsFixed(3)} '
          'bass=${_rawBass.toStringAsFixed(3)} '
          'mid=${_rawMid.toStringAsFixed(3)} '
          'high=${_rawHigh.toStringAsFixed(3)} '
          'beat=${_beat.toStringAsFixed(2)} beats=$_beatsSeen '
          'vol=${vol.toStringAsFixed(2)}',
        ),
      );
    }

    // Фон обновляем не чаще 30 раз в секунду: градиенты и свечения
    // большие, и на слабых устройствах лишние кадры заметно греют GPU.
    // Для медленного перелива и огибающих 30 Гц визуально не отличить
    // от 60 Гц, зато нагрузка вдвое ниже. На паузе гасим ещё сильнее:
    // плавное затухание при 5 Гц, а когда значения замерли — notifier
    // вообще не трогаем.
    _sinceGlow += dt;
    final minStep = playing ? (_lowPower ? 0.066 : 0.033) : 0.2;
    if (_sinceGlow >= minStep || _beatFlash) {
      _sinceGlow = 0;
      _beatFlash = false;
      // Notifier трогаем только при заметном изменении: иначе каждый кадр
      // перерисовывает фон и греет устройство даже на паузе.
      final previous = _surface;
      if (previous == null || _changed(previous, surface)) {
        _surface = surface;
        _glow.value = surface;
      }
    }
  }

  bool _changed(RhythmState a, RhythmState b) {
    const eps = 0.006;
    return a.live != b.live ||
        (a.bass - b.bass).abs() > eps ||
        (a.mid - b.mid).abs() > eps ||
        (a.high - b.high).abs() > eps ||
        (a.level - b.level).abs() > eps ||
        (a.beat - b.beat).abs() > eps ||
        (a.previousBeat - b.previousBeat).abs() > eps ||
        (a.phase - b.phase).abs() > 0.05;
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _ticker.dispose();
    _levels?.cancel();
    _session?.cancel();
    _visualizer.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    return RepaintBoundary(
      child: CustomPaint(
        painter: _BackdropPainter(
          _glow,
          widget.palette,
          _lowPower,
          widget.style,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.glow, this.palette, this.lowPower, this.style)
    : super(repaint: glow);

  final ValueListenable<RhythmState> glow;
  final TrackPalette palette;
  final bool lowPower;
  final PlayerStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final s = glow.value;
    final w = size.width;
    final h = size.height;
    final shortest = math.min(w, h);
    final rect = Offset.zero & size;

    final live = s.live;
    // «Сила реакции» из настроек ослабляет или усиливает все движения
    // фона разом: 0 — спокойная картинка, 1 — как задумано, 1.5 — ярче.
    final react = style.reaction;
    final bass = live ? (s.bass * react).clamp(0.0, 1.0) : 0.0;
    final mid = live ? (s.mid * react).clamp(0.0, 1.0) : 0.0;
    final high = live ? (s.high * react).clamp(0.0, 1.0) : 0.0;
    final level = live ? (s.level * react).clamp(0.0, 1.0) : 0.0;
    final beat = live ? (s.beat * react).clamp(0.0, 1.0) : 0.0;

    // Свой фон вместо палитры обложки: сплошной цвет или градиент из
    // настроек. Реакция на музыку остаётся, но рисуется мягче и в цвете
    // акцента, чтобы выбранные цвета не «перекрашивались» обложкой.
    if (style.background != PlayerBackground.cover) {
      _paintCustomBackground(canvas, size, s, bass, mid, level, beat);
      return;
    }

    // Основа: тёмный градиент, сверху подкрашенный обложкой, в середине —
    // вторым её оттенком. Поэтому фон не однотонный даже без движения.
    final top = Color.lerp(
      palette.base,
      palette.accent,
      (0.08 + level * 0.12 + beat * 0.30).clamp(0.0, 0.62),
    )!;
    final middle = Color.lerp(
      palette.deep,
      palette.accentAlt,
      (0.07 + level * 0.09 + beat * 0.10).clamp(0.0, 0.28),
    )!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, middle, const Color(0xFF05070A)],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(rect),
    );

    final driftX = math.sin(s.phase * 0.62) * w * 0.10;
    final driftY = math.cos(s.phase * 0.47) * h * 0.06;

    // Две медленно вращающиеся полосы света: accent и accentAlt перетекают
    // друг в друга, и градиент «переливается» на протяжении трека.
    // В лёгком режиме их не рисуем: это самые большие заливки на экране.
    if (!lowPower) {
      final colorShift = 0.5 + 0.5 * math.sin(s.phase * 0.35);
      _beam(
        canvas,
        size,
        angle: s.phase * 0.85,
        shift: Offset(driftX * 0.6, driftY),
        color: Color.lerp(palette.accentAlt, palette.glow, colorShift * 0.55)!,
        alpha: (0.05 + level * 0.10 + beat * 0.16).clamp(0.0, 0.32),
      );
      _beam(
        canvas,
        size,
        angle: -s.phase * 0.58 + 1.1,
        shift: Offset(-driftX, -driftY * 0.7),
        color: Color.lerp(
          palette.accent,
          palette.accentAlt,
          0.30 + 0.30 * colorShift,
        )!,
        alpha: (0.04 + level * 0.08 + beat * 0.11).clamp(0.0, 0.26),
      );
    }

    final coverCenter = Offset(w * 0.5, h * 0.33);

    // Свечение за обложкой: сильнее всего откликается на бас и удар.
    _glowAt(
      canvas,
      coverCenter,
      shortest * (0.48 + 0.08 * bass + 0.36 * beat),
      Color.lerp(
        palette.accent,
        palette.glow,
        (high * 0.30 + beat * 0.55).clamp(0.0, 1.0),
      )!.withValues(
        alpha: (0.05 + 0.08 * level + 0.52 * beat).clamp(0.0, 0.74),
      ),
    );

    // Короткая яркая «вспышка» на весь экран строго в момент удара — она
    // гаснет за ~150 мс, поэтому глаз читает её как ритм, а не как дыхание.
    if (beat > 0.05) {
      _glowAt(
        canvas,
        Offset(w * 0.5, h * 0.42),
        shortest * (0.85 + 0.35 * beat),
        palette.glow.withValues(alpha: (0.20 * beat).clamp(0.0, 0.20)),
      );
    }

    // Боковые пятна другого оттенка — цветной перелив по краям.
    _glowAt(
      canvas,
      Offset(w * 0.10 + driftX, h * 0.58 + driftY),
      shortest * (0.40 + 0.22 * mid),
      palette.accentAlt.withValues(
        alpha: (0.05 + 0.20 * mid + 0.08 * beat).clamp(0.0, 0.34),
      ),
    );
    _glowAt(
      canvas,
      Offset(w * 0.92 - driftX * 0.8, h * 0.14 - driftY),
      shortest * (0.34 + 0.18 * high),
      Color.lerp(
        palette.glow,
        palette.accentAlt,
        0.35,
      )!.withValues(alpha: (0.03 + 0.13 * high).clamp(0.0, 0.20)),
    );
    _glowAt(
      canvas,
      Offset(w * (0.5 + 0.16 * math.sin(s.phase * 0.4)), h * 0.94),
      shortest * (0.50 + 0.16 * level),
      palette.accent.withValues(
        alpha: (0.03 + 0.10 * level + 0.05 * beat).clamp(0.0, 0.18),
      ),
    );

    // Кольца от реальных басовых ударов — двумя оттенками по очереди.
    if (live) {
      final previous = (s.previousBeat * react).clamp(0.0, 1.0);
      _ring(canvas, coverCenter, shortest, 1 - beat, beat, palette.glow);
      _ring(
        canvas,
        coverCenter,
        shortest,
        1 - previous,
        previous,
        palette.accentAlt,
      );
    }

    // Виньетка по краям и мягкое затемнение снизу: обложка и подписи
    // остаются читаемыми на любом цвете.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.25),
          radius: 1.05,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.44)],
          stops: const [0.52, 1.0],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0x00000000), Color(0x5C000000)],
          stops: [0.0, 0.62, 1.0],
        ).createShader(rect),
    );
  }

  /// Фон из настроек: сплошной цвет или градиент плюс мягкие пятна
  /// в акцентном цвете. Здесь нет лучей и колец — выбранный цвет должен
  /// оставаться главным, а реакция на музыку лишь слегка «дышит».
  void _paintCustomBackground(
    Canvas canvas,
    Size size,
    RhythmState s,
    double bass,
    double mid,
    double level,
    double beat,
  ) {
    final w = size.width;
    final h = size.height;
    final shortest = math.min(w, h);
    final rect = Offset.zero & size;
    final top = style.topColor;
    final bottom = style.bottomColor;

    if (style.background == PlayerBackground.solid) {
      canvas.drawRect(rect, Paint()..color = top);
    } else {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, bottom],
          ).createShader(rect),
      );
    }

    if (!s.live || style.reaction <= 0.001) return;

    // Свечение берём из акцента, а если он не выбран — из самого фона,
    // чтобы пятна не спорили с пользовательскими цветами.
    final glow =
        style.accentColor ?? Color.lerp(top, Colors.white, 0.32) ?? top;
    final driftX = math.sin(s.phase * 0.62) * w * 0.06;
    final driftY = math.cos(s.phase * 0.47) * h * 0.04;

    _glowAt(
      canvas,
      Offset(w * 0.5, h * 0.34),
      shortest * (0.44 + 0.20 * beat),
      glow.withValues(
        alpha: (0.04 + 0.05 * level + 0.20 * beat).clamp(0.0, 0.32),
      ),
    );
    _glowAt(
      canvas,
      Offset(w * 0.14 + driftX, h * 0.68 + driftY),
      shortest * (0.34 + 0.16 * bass),
      glow.withValues(alpha: (0.03 + 0.09 * bass).clamp(0.0, 0.16)),
    );
    _glowAt(
      canvas,
      Offset(w * 0.88 - driftX, h * 0.18 - driftY),
      shortest * (0.30 + 0.14 * mid),
      glow.withValues(alpha: (0.02 + 0.07 * mid).clamp(0.0, 0.13)),
    );

    // Мягкая виньетка: нижняя панель и подписи остаются читаемыми.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0x00000000), Color(0x4D000000)],
          stops: [0.0, 0.64, 1.0],
        ).createShader(rect),
    );
  }

  /// Широкая полоса света, вращающаяся вокруг центра экрана.
  void _beam(
    Canvas canvas,
    Size size, {
    required double angle,
    required Offset shift,
    required Color color,
    required double alpha,
  }) {
    if (alpha <= 0.004) return;
    final center = Offset(size.width / 2, size.height / 2) + shift;
    final side = size.longestSide * 1.8;
    final paintRect = Rect.fromCenter(
      center: center,
      width: side,
      height: side,
    );
    final shader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: alpha),
        color.withValues(alpha: 0),
      ],
      stops: const [0.38, 0.5, 0.62],
    ).createShader(paintRect);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.translate(-center.dx, -center.dy);
    // Квадрат со стороной 1.8 от длинной стороны экрана с запасом
    // закрывает повёрнутую область. Раньше рисовали почти в 3 раза
    // больше — это давало огромный overdraw на каждом кадре.
    canvas.drawRect(
      paintRect,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.plus,
    );
    canvas.restore();
  }

  void _glowAt(Canvas canvas, Offset center, double radius, Color color) {
    if (radius <= 1) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0.0, 1.0],
        ).createShader(rect),
    );
  }

  void _ring(
    Canvas canvas,
    Offset center,
    double shortest,
    double progress,
    double strength,
    Color color,
  ) {
    if (strength <= 0.02 || progress <= 0 || progress >= 1) return;
    final radius = shortest * (0.16 + 0.70 * progress);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 + 2.6 * strength
        ..color = color.withValues(alpha: 0.30 * strength),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      oldDelegate.glow != glow ||
      oldDelegate.palette != palette ||
      oldDelegate.lowPower != lowPower ||
      oldDelegate.style != style;
}

/// Скругление обложки для выбранной формы. Для круга скругление не нужно:
/// `BoxDecoration` с `BoxShape.circle` не принимает borderRadius.
BorderRadius? coverShapeRadius(CoverShape shape, double size) {
  switch (shape) {
    case CoverShape.circle:
      return null;
    case CoverShape.rounded:
      return BorderRadius.circular(size * 0.14);
    case CoverShape.square:
      return BorderRadius.circular(size * 0.03);
  }
}

/// Обрезка обложки под выбранную форму: круг, скруглённый квадрат или
/// почти квадрат. `ClipPath` дешевле, чем несколько разных виджетов,
/// и одинаково работает для картинки и заглушки.
class _CoverClipper extends CustomClipper<Path> {
  _CoverClipper(this.shape, this.size);

  final CoverShape shape;
  final double size;

  @override
  Path getClip(Size s) {
    final rect = Offset.zero & s;
    switch (shape) {
      case CoverShape.circle:
        return Path()..addOval(rect);
      case CoverShape.rounded:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            rect,
            Radius.circular(math.min(s.shortestSide * 0.14, size * 0.14)),
          ),
        );
      case CoverShape.square:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            rect,
            Radius.circular(math.min(s.shortestSide * 0.03, size * 0.03)),
          ),
        );
    }
  }

  @override
  bool shouldReclip(_CoverClipper oldClipper) =>
      oldClipper.shape != shape || (oldClipper.size - size).abs() > 0.5;
}
