import 'package:flutter/material.dart';

import 'player_controller.dart';
import 'theme.dart';
import 'widgets/track_tile.dart';

Future<void> showQueue(BuildContext context, PlayerController controller) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: _QueueSheet(controller: controller),
    ),
  );
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final queue = controller.queue;
        final current = controller.current;
        final next = <int>[
          if (queue.isNotEmpty)
            for (var step = 1; step < queue.length; step++)
              (controller.index + step) % queue.length,
        ];

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  const Text(
                    'Очередь',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    tracksCount(queue.length),
                    style: const TextStyle(
                      fontSize: 12,
                      color: SpColor.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  SpIconButton(
                    icon: Icons.close,
                    tooltip: 'Закрыть',
                    iconSize: 20,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: SpColor.divider),
            Expanded(
              child: queue.isEmpty
                  ? const Center(
                      child: Text(
                        'Очередь пуста',
                        style: TextStyle(color: SpColor.textSecondary),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        const _Label('Сейчас играет'),
                        if (current != null)
                          TrackTile(
                            track: current,
                            isCurrent: true,
                            playing: controller.playing,
                            onTap: () => controller.playAt(controller.index),
                          ),
                        if (next.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Divider(height: 1, color: SpColor.divider),
                          const _Label('Далее'),
                          for (final i in next)
                            TrackTile(
                              track: queue[i],
                              isCurrent: false,
                              playing: controller.playing,
                              onTap: () => controller.playAt(i),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: SpColor.textSecondary,
        ),
      ),
    );
  }
}
