import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Палитра Spotify: глубокий чёрный фон, тёмные карточки и зелёный акцент.
abstract final class SpColor {
  static const black = Color(0xFF000000);
  static const bg = Color(0xFF121212);
  static const bgDeep = Color(0xFF0A0A0A);
  static const card = Color(0xFF181818);
  static const cardHover = Color(0xFF282828);
  static const chip = Color(0xFF242424);
  static const green = Color(0xFF1DB954);
  static const greenBright = Color(0xFF1ED760);
  static const text = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFB3B3B3);
  static const textMuted = Color(0xFF7A7A7A);
  static const divider = Color(0xFF282828);
  static const liked = Color(0xFF450AF5);
  static const likedLight = Color(0xFF8E8EE5);
}

/// `0:42`, `3:45`, `1:02:09`.
String fmtDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  return h > 0
      ? '$h:$mm:${s.toString().padLeft(2, '0')}'
      : '$mm:${s.toString().padLeft(2, '0')}';
}

String fmtMs(int ms) => fmtDuration(Duration(milliseconds: ms));

/// `45 мин`, `3 ч`, `12 ч 40 мин` — для статистики прослушивания.
String fmtListening(Duration d) {
  if (d.inSeconds < 60) return 'меньше минуты';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  if (hours == 0) return '$minutes мин';
  return minutes == 0 ? '$hours ч' : '$hours ч $minutes мин';
}

/// Компактный вариант: `<1 мин`, `45 мин`, `12 ч`.
String fmtListeningShort(Duration d) {
  if (d.inSeconds < 60) return '<1 мин';
  if (d.inMinutes < 60) return '${d.inMinutes} мин';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  return minutes == 0 ? '$hours ч' : '$hours ч $minutes мин';
}

String tracksWord(int n) {
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) return 'треков';
  if (mod10 == 1) return 'трек';
  if (mod10 >= 2 && mod10 <= 4) return 'трека';
  return 'треков';
}

String tracksCount(int n) => '$n ${tracksWord(n)}';

String playlistsWord(int n) {
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) return 'плейлистов';
  if (mod10 == 1) return 'плейлист';
  if (mod10 >= 2 && mod10 <= 4) return 'плейлиста';
  return 'плейлистов';
}

String playlistsCount(int n) => '$n ${playlistsWord(n)}';

/// Полная длительность трека: сначала реальная из плеера, затем метаданные.
Duration totalDuration(Duration? playerDuration, Duration fallback) {
  if (playerDuration != null && playerDuration.inMilliseconds > 0) {
    return playerDuration;
  }
  return fallback;
}

const _seedColors = <Color>[
  Color(0xFF8D67AB),
  Color(0xFF1E3264),
  Color(0xFFE8115B),
  Color(0xFF148A08),
  Color(0xFFBC5900),
  Color(0xFF503750),
  Color(0xFF0D73EC),
  Color(0xFFA56752),
  Color(0xFF477D95),
  Color(0xFF7358FF),
];

/// Цвет шапки, стабильно зависящий от названия подборки.
Color spSeedColor(String seed) {
  if (seed.isEmpty) return const Color(0xFF503750);
  return _seedColors[seed.hashCode.abs() % _seedColors.length];
}

LinearGradient spHeaderGradient(Color seed) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [seed, SpColor.bg],
  stops: const [0.0, 0.92],
);

/// Слайдер в стиле Spotify: тонкий белый трек и небольшая точка.
SliderThemeData spSliderTheme({
  Color active = Colors.white,
  Color inactive = const Color(0xFF4D4D4D),
  double trackHeight = 4,
  double thumbRadius = 6,
  bool showThumb = true,
}) {
  return SliderThemeData(
    trackHeight: trackHeight,
    activeTrackColor: active,
    inactiveTrackColor: inactive,
    thumbColor: active,
    overlayColor: active.withValues(alpha: 0.12),
    thumbShape: showThumb
        ? RoundSliderThumbShape(enabledThumbRadius: thumbRadius)
        : SliderComponentShape.noThumb,
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
  );
}

/// Заголовок секции с необязательной ссылкой «Все».
class SpSectionHeader extends StatelessWidget {
  const SpSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.4,
              height: 1.2,
            ),
          ),
        ),
        if (onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: SpColor.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(actionLabel ?? 'Все'),
          ),
      ],
    );
  }
}

/// Круглая иконка-кнопка с областью нажатия не меньше 44 dp.
class SpIconButton extends StatelessWidget {
  const SpIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.active = false,
    this.color,
    this.iconSize = 22,
    this.size = 44,
    this.badge,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool active;
  final Color? color;
  final double iconSize;
  final double size;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final tint = onPressed == null
        ? SpColor.textMuted
        : (color ?? (active ? SpColor.green : SpColor.textSecondary));

    Widget child = Icon(icon, size: iconSize, color: tint);
    if (active || badge != null) {
      child = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          child,
          Positioned(
            bottom: -7,
            child: badge != null
                ? Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: SpColor.green,
                    ),
                  )
                : Container(
                    width: 3.5,
                    height: 3.5,
                    decoration: const BoxDecoration(
                      color: SpColor.green,
                      shape: BoxShape.circle,
                    ),
                  ),
          ),
        ],
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: child,
        splashRadius: size / 2,
      ),
    );
  }
}

/// Большая круглая кнопка воспроизведения.
class SpPlayButton extends StatelessWidget {
  const SpPlayButton({
    super.key,
    required this.onPressed,
    this.playing = false,
    this.loading = false,
    this.size = 48,
    this.background = SpColor.green,
    this.foreground = SpColor.black,
    this.tooltip,
  });

  final VoidCallback? onPressed;
  final bool playing;
  final bool loading;
  final double size;
  final Color background;
  final Color foreground;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final enabled = !loading && onPressed != null;
    return Tooltip(
      message: tooltip ?? (playing ? 'Пауза' : 'Слушать'),
      child: Material(
        color: background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: loading
                  ? SizedBox(
                      width: size * 0.4,
                      height: size * 0.4,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: foreground,
                      ),
                    )
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween(
                            begin: 0.82,
                            end: 1.0,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        key: ValueKey(playing),
                        size: size * 0.62,
                        color: foreground,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Тёмная карточка Spotify с подсветкой при наведении.
class SpCard extends StatelessWidget {
  const SpCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(12),
    this.radius = 8,
    this.color = SpColor.card,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        splashColor: Colors.white.withValues(alpha: 0.04),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Круглый аватар с инициалами — вместо безликой иконки профиля.
class SpAvatar extends StatelessWidget {
  const SpAvatar({
    super.key,
    required this.name,
    this.size = 40,
    this.onTap,
    this.tooltip,
  });

  final String name;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  /// Инициалы из букв: телефоны и логины без букв дают `null` — тогда
  /// показываем иконку человека вместо «+7».
  String? get _initials {
    final words = name
        .trim()
        .split(RegExp(r'[\s._\-@+]+'))
        .map((w) => w.replaceFirst(RegExp(r'^[^\p{L}]+', unicode: true), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return null;
    if (words.length == 1) {
      final w = words.first;
      return w.substring(0, w.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${words.first[0]}${words[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final seed = spSeedColor(name);
    final initials = _initials;
    final avatar = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [seed, Color.lerp(seed, Colors.black, 0.45)!],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: initials == null
          ? Icon(
              Icons.person_rounded,
              size: size * 0.52,
              color: Colors.white.withValues(alpha: 0.9),
            )
          : Text(
              initials,
              style: TextStyle(
                fontSize: size * 0.34,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.2,
              ),
            ),
    );
    if (onTap == null) return avatar;
    return Tooltip(
      message: tooltip ?? 'Профиль',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: avatar,
        ),
      ),
    );
  }
}

/// Сердечко с пружинистым «прыжком» при нажатии.
class SpLikeButton extends StatefulWidget {
  const SpLikeButton({
    super.key,
    required this.liked,
    required this.onPressed,
    this.size = 44,
    this.iconSize = 22,
    this.tooltip,
  });

  final bool liked;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final String? tooltip;

  @override
  State<SpLikeButton> createState() => _SpLikeButtonState();
}

class _SpLikeButtonState extends State<SpLikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.34,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.34,
        end: 0.9,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 32,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.9,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 38,
    ),
  ]).animate(_bounce);

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  void _tap() {
    final onPressed = widget.onPressed;
    if (onPressed == null) return;
    _bounce.forward(from: 0);
    onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.liked ? SpColor.green : SpColor.textSecondary;
    return Tooltip(
      message:
          widget.tooltip ??
          (widget.liked ? 'Убрать из «Мне нравится»' : 'Мне нравится'),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: IconButton(
          padding: EdgeInsets.zero,
          splashRadius: widget.size / 2,
          onPressed: widget.onPressed == null ? null : _tap,
          icon: ScaleTransition(
            scale: _scale,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween(begin: 0.7, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              child: Icon(
                widget.liked ? Icons.favorite : Icons.favorite_border,
                key: ValueKey(widget.liked),
                size: widget.iconSize,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Живые «полоски эквалайзера» вместо статичной иконки играющего трека.
class SpPlayingBars extends StatefulWidget {
  const SpPlayingBars({
    super.key,
    this.playing = true,
    this.size = 18,
    this.color = SpColor.green,
    this.bars = 3,
  });

  final bool playing;
  final double size;
  final Color color;
  final int bars;

  @override
  State<SpPlayingBars> createState() => _SpPlayingBarsState();
}

class _SpPlayingBarsState extends State<SpPlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 980),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(SpPlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (widget.playing) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value * math.pi * 2;
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < widget.bars; i++)
                Container(
                  width: widget.size / (widget.bars * 2 - 0.5),
                  height: widget.size * _barHeight(i, t),
                  margin: EdgeInsets.symmetric(horizontal: widget.size * 0.05),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  double _barHeight(int i, double t) {
    if (!widget.playing) {
      const rest = [0.35, 0.62, 0.44];
      return rest[i % rest.length];
    }
    final phase = i * 1.45;
    return 0.24 + 0.76 * (0.5 + 0.5 * math.sin(t + phase));
  }
}

/// Общий переход между экранами: мягкое появление снизу.
class SpPageTransitionsBuilder extends PageTransitionsBuilder {
  const SpPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.045),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
