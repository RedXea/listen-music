import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'theme.dart';

Future<void> showLyrics(BuildContext context, PlayerController controller) {
  final track = controller.current;
  if (track == null) return Future.value();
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
      child: _LyricsSheet(api: controller.api, track: track),
    ),
  );
}

class _LyricsSheet extends StatefulWidget {
  const _LyricsSheet({required this.api, required this.track});

  final YmApi api;
  final YmTrack track;

  @override
  State<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<_LyricsSheet> {
  late final Future<String?> _future = widget.api.lyrics(widget.track);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Текст песни',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.track.title} · ${widget.track.artists}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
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
          child: FutureBuilder<String?>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(
                  child: CircularProgressIndicator(color: SpColor.green),
                );
              }
              final text = snap.data;
              if (snap.hasError || text == null || text.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lyrics_outlined,
                          size: 40,
                          color: SpColor.textMuted,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Текст для этого трека не найден.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: SpColor.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: SelectableText(
                      text,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.65,
                        color: Color(0xFFE8E8EA),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
