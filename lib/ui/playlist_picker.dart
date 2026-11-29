import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'widgets/playlist_cover.dart';

/// Диалог создания плейлиста. Возвращает созданный плейлист или null.
Future<YmPlaylist?> showCreatePlaylist(
  BuildContext context, {
  required YmApi api,
  required int uid,
  required PlayerController player,
}) async {
  var value = '';
  var public = true;
  final created = await showDialog<({String title, bool public})?>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: SpColor.cardHover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Новый плейлист'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              autofocus: true,
              maxLength: 100,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Название плейлиста',
                counterText: '',
              ),
              onChanged: (v) => value = v,
              onFieldSubmitted: (v) => Navigator.of(dialogContext).pop(
                (title: v.trim(), public: public),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: public,
              title: const Text('Виден другим слушателям'),
              onChanged: (v) => setState(() => public = v),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: TextButton.styleFrom(foregroundColor: SpColor.textSecondary),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              (title: value.trim(), public: public),
            ),
            style: TextButton.styleFrom(foregroundColor: SpColor.text),
            child: const Text('Создать'),
          ),
        ],
      ),
    ),
  );
  if (created == null || created.title.isEmpty) return null;
  try {
    final playlist = await api.createPlaylist(
      uid,
      created.title,
      visibilityPublic: created.public,
    );
    player.bumpLibrary();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Плейлист «${playlist.title}» создан')),
      );
    }
    return playlist;
  } catch (e) {
    await diagLog('PLAYLIST_CREATE_ERROR $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось создать плейлист')),
      );
    }
    return null;
  }
}

/// Лист «Добавить в плейлист» с возможностью создать новый.
Future<void> showAddToPlaylist(
  BuildContext context, {
  required YmApi api,
  required int uid,
  required PlayerController player,
  required YmTrack track,
}) async {
  final playlists = await _loadPlaylists(api, player);
  if (!context.mounted) return;

  final result = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: SpColor.cardHover,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Добавить в плейлист',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            ListTile(
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: SpColor.card,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Icon(Icons.add, color: SpColor.text),
              ),
              title: const Text('Новый плейлист'),
              onTap: () => Navigator.of(sheetContext).pop(_createMarker),
            ),
            if (playlists.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 18),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Плейлистов пока нет — создайте первый.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SpColor.textSecondary,
                    ),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (context, i) {
                    final p = playlists[i];
                    return ListTile(
                      leading: PlaylistCover(
                        source: playlistCoverSource(
                          p,
                          player.playlistCover(p),
                        ),
                        size: 44,
                      ),
                      title: Text(
                        p.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        tracksCount(p.trackCount),
                        style: const TextStyle(
                          fontSize: 12,
                          color: SpColor.textSecondary,
                        ),
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(p),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );

  if (result == null || !context.mounted) return;

  YmPlaylist? target;
  if (identical(result, _createMarker)) {
    target = await showCreatePlaylist(
      context,
      api: api,
      uid: uid,
      player: player,
    );
  } else if (result is YmPlaylist) {
    target = result;
  }
  if (target == null || !context.mounted) return;

  try {
    await api.addTrackToPlaylist(uid, target.kind, track);
    player.bumpLibrary();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('«${track.title}» добавлен в «${target.title}»'),
        ),
      );
    }
  } catch (e) {
    await diagLog('PLAYLIST_ADD_ERROR $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось добавить трек в плейлист')),
      );
    }
  }
}

const Object _createMarker = Object();

Future<List<YmPlaylist>> _loadPlaylists(
  YmApi api,
  PlayerController player,
) async {
  try {
    return await api.playlists(player.login, player.uid);
  } catch (e) {
    await diagLog('PLAYLIST_LIST_ERROR $e');
    return const [];
  }
}
