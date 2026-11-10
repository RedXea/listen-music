import 'package:flutter/material.dart';

import '../core/models.dart';
import 'player_controller.dart';
import 'playlist_picker.dart';
import 'similar_screen.dart';
import 'theme.dart';
import 'widgets/track_tile.dart';

/// Небольшое меню трека для списков: добавить в плейлист или открыть
/// подборку похожих. Полный плеер и плейлист показывают своё расширенное
/// меню, но пункт «Похожие треки» есть везде.
Future<void> showTrackMenu(
  BuildContext context, {
  required PlayerController player,
  required YmTrack track,
}) async {
  final action = await showModalBottomSheet<String>(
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
              leading: CoverArt(url: track.coverUrl('100x100'), size: 46),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                track.artists,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(height: 1, color: SpColor.divider),
            ListTile(
              leading: const Icon(
                Icons.playlist_play_rounded,
                color: SpColor.textSecondary,
              ),
              title: const Text('Играть следующим'),
              onTap: () => Navigator.of(sheetContext).pop('next'),
            ),
            ListTile(
              leading: const Icon(
                Icons.queue_play_next_rounded,
                color: SpColor.textSecondary,
              ),
              title: const Text('В очередь'),
              onTap: () => Navigator.of(sheetContext).pop('queue'),
            ),
            ListTile(
              leading: const Icon(
                Icons.playlist_add,
                color: SpColor.textSecondary,
              ),
              title: const Text('Добавить в плейлист'),
              onTap: () => Navigator.of(sheetContext).pop('playlist'),
            ),
            ListTile(
              leading: const Icon(
                Icons.auto_awesome,
                color: SpColor.textSecondary,
              ),
              title: const Text('Похожие треки'),
              onTap: () => Navigator.of(sheetContext).pop('similar'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'next':
      await player.playNext(track);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Трек будет играть следующим')),
      );
      break;
    case 'queue':
      await player.addToQueue(track);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Добавлено в очередь')));
      break;
    case 'playlist':
      await showAddToPlaylist(
        context,
        api: player.api,
        uid: player.uid,
        player: player,
        track: track,
      );
      break;
    case 'similar':
      await openSimilarTracks(
        context,
        api: player.api,
        player: player,
        track: track,
      );
      break;
  }
}
