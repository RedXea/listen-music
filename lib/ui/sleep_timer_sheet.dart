import 'package:flutter/material.dart';

import 'player_controller.dart';
import 'theme.dart';

/// Лист «Таймер сна»: остановить музыку через N минут или после трека.
Future<void> showSleepTimerSheet(
  BuildContext context,
  PlayerController player,
) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _SleepTimerSheet(player: player),
  );
}

class _SleepTimerSheet extends StatelessWidget {
  const _SleepTimerSheet({required this.player});

  final PlayerController player;

  static const _options = <Duration>[
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(minutes: 60),
    Duration.zero,
  ];

  String _label(Duration option) {
    if (option == Duration.zero) return 'После текущего трека';
    return '${option.inMinutes} минут';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final remaining = player.sleepRemaining;
        final status = player.sleepAtTrackEnd
            ? 'Остановится после текущего трека'
            : remaining != null
            ? 'Остановится через ${fmtDuration(remaining)}'
            : 'Музыка не остановится сама';
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      color: SpColor.chip,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.bedtime_outlined,
                      size: 22,
                      color: SpColor.green,
                    ),
                  ),
                  title: const Text(
                    'Таймер сна',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.3,
                    ),
                  ),
                  subtitle: Text(
                    status,
                    style: const TextStyle(
                      fontSize: 12,
                      color: SpColor.textSecondary,
                    ),
                  ),
                ),
                const Divider(height: 1, color: SpColor.divider),
                ListTile(
                  leading: Icon(
                    Icons.timer_off_outlined,
                    color: player.sleepActive
                        ? SpColor.green
                        : SpColor.textSecondary,
                  ),
                  title: const Text('Выключить'),
                  trailing: player.sleepActive
                      ? const Icon(Icons.check, color: SpColor.green)
                      : null,
                  onTap: () {
                    player.setSleepTimer(null);
                    Navigator.of(context).pop();
                  },
                ),
                for (final option in _options)
                  ListTile(
                    leading: Icon(
                      option == Duration.zero
                          ? Icons.music_note_outlined
                          : Icons.timer_outlined,
                      color: player.sleepChoice == option
                          ? SpColor.green
                          : SpColor.textSecondary,
                    ),
                    title: Text(_label(option)),
                    trailing: player.sleepChoice == option
                        ? const Icon(Icons.check, color: SpColor.green)
                        : null,
                    onTap: () {
                      player.setSleepTimer(option);
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
