import 'package:flutter/material.dart';

import '../core/player_style.dart';
import 'player_controller.dart';
import 'theme.dart';

/// Лист «Оформление плеера»: форма обложки, фон и акцент.
///
/// Все изменения применяются сразу — экран под листом не нужен, а плеер
/// виден за полупрозрачной шторкой. Настройки сохраняются в `settings.json`.
Future<void> showPlayerStyleSheet(
  BuildContext context,
  PlayerController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _PlayerStyleSheet(controller: controller),
  );
}

class _PlayerStyleSheet extends StatelessWidget {
  const _PlayerStyleSheet({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final style = controller.playerStyle;
        final accent = style.accentColor ?? SpColor.greenBright;
        final preset = _presetIndex(style);
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(accent),
                const SizedBox(height: 22),
                const _Label('Готовые варианты'),
                const SizedBox(height: 10),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: PlayerStyle.presets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final item = PlayerStyle.presets[index];
                      return _PresetCard(
                        preset: item,
                        index: index,
                        selected: preset == index,
                        onTap: () => controller.setPlayerStyle(item),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 22),
                const Divider(height: 1, color: SpColor.divider),
                const SizedBox(height: 18),

                const _Label('Обложка'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Choice(
                      label: 'Винил',
                      icon: Icons.album_rounded,
                      selected: style.coverShape == CoverShape.circle,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(coverShape: CoverShape.circle),
                      ),
                    ),
                    _Choice(
                      label: 'Скруглённая',
                      icon: Icons.rounded_corner,
                      selected: style.coverShape == CoverShape.rounded,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(coverShape: CoverShape.rounded),
                      ),
                    ),
                    _Choice(
                      label: 'Квадрат',
                      icon: Icons.crop_square_rounded,
                      selected: style.coverShape == CoverShape.square,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(coverShape: CoverShape.square),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: style.coverSpin,
                  onChanged: (value) => controller.setPlayerStyle(
                    style.copyWith(coverSpin: value),
                  ),
                  activeThumbColor: Colors.black,
                  activeTrackColor: accent,
                  secondary: const Icon(
                    Icons.rotate_right_rounded,
                    size: 22,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text(
                    'Вращение',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Крутить обложку, пока играет музыка',
                    style: TextStyle(fontSize: 11.5, color: SpColor.textMuted),
                  ),
                ),
                _SliderRow(
                  icon: Icons.graphic_eq_rounded,
                  title: 'Пульсация',
                  subtitle: 'Насколько обложка реагирует на удар',
                  value: style.pulse,
                  accent: accent,
                  onChanged: (value) =>
                      controller.setPlayerStyle(style.copyWith(pulse: value)),
                ),
                const SizedBox(height: 14),

                const Divider(height: 1, color: SpColor.divider),
                const SizedBox(height: 18),
                const _Label('Фон'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Choice(
                      label: 'Из обложки',
                      icon: Icons.auto_awesome_rounded,
                      selected: style.background == PlayerBackground.cover,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(background: PlayerBackground.cover),
                      ),
                    ),
                    _Choice(
                      label: 'Градиент',
                      icon: Icons.gradient_rounded,
                      selected: style.background == PlayerBackground.gradient,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(background: PlayerBackground.gradient),
                      ),
                    ),
                    _Choice(
                      label: 'Цвет',
                      icon: Icons.format_color_fill_rounded,
                      selected: style.background == PlayerBackground.solid,
                      accent: accent,
                      onTap: () => controller.setPlayerStyle(
                        style.copyWith(background: PlayerBackground.solid),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 46,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kBackgroundSwatches.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final pair = kBackgroundSwatches[index];
                      return _BackgroundSwatch(
                        top: pair.$1,
                        bottom: pair.$2,
                        accent: accent,
                        selected:
                            style.backgroundTop == pair.$1.toARGB32() &&
                            style.backgroundBottom == pair.$2.toARGB32(),
                        onTap: () => controller.setPlayerStyle(
                          style.copyWith(
                            backgroundTop: pair.$1.toARGB32(),
                            backgroundBottom: pair.$2.toARGB32(),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                _SliderRow(
                  icon: Icons.waves_rounded,
                  title: 'Реакция фона',
                  subtitle: 'Спокойный фон или яркие вспышки в такт',
                  value: style.reaction,
                  accent: accent,
                  onChanged: (value) => controller.setPlayerStyle(
                    style.copyWith(reaction: value),
                  ),
                ),
                const SizedBox(height: 14),

                const Divider(height: 1, color: SpColor.divider),
                const SizedBox(height: 18),
                const _Label('Акцент'),
                const SizedBox(height: 4),
                const Text(
                  'Кнопки, ползунок прогресса и подсветка',
                  style: TextStyle(fontSize: 11.5, color: SpColor.textMuted),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _AccentSwatch(
                        color: null,
                        selected: style.accent == 0,
                        onTap: () => controller.setPlayerStyle(
                          style.copyWith(accent: 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final color in kAccentSwatches) ...[
                        _AccentSwatch(
                          color: color,
                          selected: style.accent == color.toARGB32(),
                          onTap: () => controller.setPlayerStyle(
                            style.copyWith(accent: color.toARGB32()),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Оформление сохраняется автоматически и действует '
                        'на всех треках.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: SpColor.textMuted,
                        ),
                      ),
                    ),
                    if (style != PlayerStyle.defaults)
                      TextButton(
                        onPressed: () =>
                            controller.setPlayerStyle(PlayerStyle.defaults),
                        style: TextButton.styleFrom(
                          foregroundColor: SpColor.textSecondary,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text('Сбросить'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header(Color accent) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          child: const Icon(
            Icons.palette_rounded,
            color: Colors.black,
            size: 23,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Оформление плеера',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.4,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Обложка, цвета и фон — как удобно вам',
                style: TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int? _presetIndex(PlayerStyle style) {
    final index = PlayerStyle.presets.indexOf(style);
    return index < 0 ? null : index;
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: SpColor.textSecondary,
      ),
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.preset,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final PlayerStyle preset;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = preset.accentColor ?? SpColor.greenBright;
    final coverMode = preset.background == PlayerBackground.cover;
    final colors = coverMode
        ? const [Color(0xFF20242E), Color(0xFF0A0C10)]
        : [preset.topColor, preset.bottomColor];
    return SizedBox(
      width: 104,
      child: Material(
        color: selected ? SpColor.chip : SpColor.card,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            padding: const EdgeInsets.all(7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: colors,
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: preset.coverShape == CoverShape.circle
                              ? BoxShape.circle
                              : BoxShape.rectangle,
                          borderRadius: preset.coverShape == CoverShape.circle
                              ? null
                              : BorderRadius.circular(
                                  preset.coverShape == CoverShape.rounded
                                      ? 9
                                      : 2,
                                ),
                        ),
                        child: const Icon(
                          Icons.music_note_rounded,
                          size: 16,
                          color: Colors.black54,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  PlayerStyle.presetName(index),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : SpColor.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent : SpColor.chip,
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? Colors.black : SpColor.textSecondary,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.black : SpColor.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackgroundSwatch extends StatelessWidget {
  const _BackgroundSwatch({
    required this.top,
    required this.bottom,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final Color top;
  final Color bottom;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? accent : Colors.transparent,
            width: 2,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [top, bottom],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? Colors.white : Colors.transparent,
            width: 2,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color ?? SpColor.bgDeep,
            border: color == null
                ? Border.all(color: SpColor.textMuted, width: 1)
                : null,
            gradient: color == null
                ? const SweepGradient(
                    colors: [
                      Color(0xFF1DB954),
                      Color(0xFF59C8FF),
                      Color(0xFF9B7BFF),
                      Color(0xFFFF7A59),
                      Color(0xFF1DB954),
                    ],
                  )
                : null,
          ),
          child: color == null
              ? const Icon(
                  Icons.auto_awesome_rounded,
                  size: 17,
                  color: Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.accent,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final double value;
  final Color accent;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 22, color: SpColor.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: SpColor.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${(value * 100).round()}%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SpColor.textSecondary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            thumbColor: accent,
            inactiveTrackColor: SpColor.divider,
            trackHeight: 3,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: value.clamp(0.0, 1.5),
            max: 1.5,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
