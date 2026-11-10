import 'package:flutter/material.dart';

import '../core/wave_filters.dart';
import 'player_controller.dart';
import 'theme.dart';

/// Лист «Настроить поток»: какие треки играть в «Моём потоке».
Future<void> showWaveSettings(BuildContext context, PlayerController player) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _WaveSettingsSheet(player: player),
  );
}

class _WaveSettingsSheet extends StatelessWidget {
  const _WaveSettingsSheet({required this.player});

  final PlayerController player;

  static const _languages = <WaveLanguage>[
    WaveLanguage.any,
    WaveLanguage.russian,
    WaveLanguage.foreign,
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final filters = player.waveFilters;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: SpColor.green,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.tune_rounded,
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
                            'Настроить поток',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.4,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Какие треки играть в «Моём потоке»',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: SpColor.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const _Label('Язык'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final language in _languages)
                      _ChoiceChip(
                        label: language.label,
                        selected: filters.language == language,
                        onTap: () => player.setWaveFilters(
                          filters.copyWith(language: language),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                const Divider(height: 1, color: SpColor.divider),
                const SizedBox(height: 6),
                const _Label('Дополнительно'),
                _Switch(
                  icon: Icons.album_outlined,
                  title: 'Без ремиксов',
                  subtitle: 'Ремиксы, мэшапы и ускоренные версии',
                  value: filters.skipRemixes,
                  onChanged: (value) => player.setWaveFilters(
                    filters.copyWith(skipRemixes: value),
                  ),
                ),
                _Switch(
                  icon: Icons.timer_outlined,
                  title: 'Пропускать короткие',
                  subtitle: 'Треки короче минуты — интро и скиты',
                  value: filters.skipShort,
                  onChanged: (value) =>
                      player.setWaveFilters(filters.copyWith(skipShort: value)),
                ),
                _Switch(
                  icon: Icons.hourglass_bottom_rounded,
                  title: 'Пропускать длинные',
                  subtitle: 'Треки длиннее десяти минут — сеты и лонгмиксы',
                  value: filters.skipLong,
                  onChanged: (value) =>
                      player.setWaveFilters(filters.copyWith(skipLong: value)),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Фильтры применятся к следующим партиям потока.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: SpColor.textMuted,
                        ),
                      ),
                    ),
                    if (!filters.isDefault)
                      TextButton(
                        onPressed: () =>
                            player.setWaveFilters(const WaveFilters()),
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

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? SpColor.green : SpColor.chip,
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.black : SpColor.text,
            ),
          ),
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      activeThumbColor: Colors.black,
      activeTrackColor: SpColor.green,
      secondary: Icon(icon, size: 22, color: SpColor.textSecondary),
      title: Text(
        title,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 11.5, color: SpColor.textMuted),
      ),
    );
  }
}
