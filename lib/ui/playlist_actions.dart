import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/search_cards.dart';

enum PlaylistActionOutcome { canceled, updated, deleted }

class PlaylistActionResult {
  const PlaylistActionResult(this.outcome, {this.playlist});

  final PlaylistActionOutcome outcome;
  final YmPlaylist? playlist;
}

void _toast(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String label,
  String value = '',
  int maxLength = 200,
}) async {
  final controller = TextEditingController(text: value);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: SpColor.cardHover,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maxLength,
        decoration: InputDecoration(hintText: label, counterText: ''),
        onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          style: TextButton.styleFrom(foregroundColor: SpColor.textSecondary),
          child: const Text('Отмена'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
          style: TextButton.styleFrom(foregroundColor: SpColor.text),
          child: const Text('Сохранить'),
        ),
      ],
    ),
  );
}

/// Выбор обложки: свой файл, обложка альбома из каталога или сброс.
/// Изменение локальное (сервер не даёт API на смену обложки плейлиста).
Future<void> showPlaylistCoverPicker(
  BuildContext context, {
  required YmApi api,
  required PlayerController player,
  required YmPlaylist playlist,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: SpColor.cardHover,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Обложка плейлиста',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined, color: SpColor.text),
            title: const Text('Загрузить своё изображение'),
            subtitle: const Text('Сохраняется в этом приложении'),
            onTap: () => Navigator.of(sheetContext).pop('file'),
          ),
          ListTile(
            leading: const Icon(Icons.album, color: SpColor.text),
            title: const Text('Выбрать обложку альбома'),
            subtitle: const Text('Поиск по каталогу Яндекс Музыки'),
            onTap: () => Navigator.of(sheetContext).pop('catalog'),
          ),
          if (player.playlistCover(playlist) != null)
            ListTile(
              leading: const Icon(Icons.restore, color: SpColor.text),
              title: const Text('Вернуть обложку Яндекса'),
              onTap: () => Navigator.of(sheetContext).pop('reset'),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  try {
    if (choice == 'reset') {
      await player.setPlaylistCover(playlist, null);
      if (!context.mounted) return;
      _toast(context, 'Обложка плейлиста сброшена');
      return;
    }
    if (choice == 'file') {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty || !context.mounted) return;
      final path = files.first.path;
      if (path == null) return;
      final source = await savePlaylistCoverFile(
        path,
        playlist.uid,
        playlist.kind,
      );
      await player.setPlaylistCover(playlist, source);
      if (!context.mounted) return;
      _toast(context, 'Обложка обновлена');
      return;
    }
    if (choice == 'catalog') {
      if (!context.mounted) return;
      await _pickCoverFromCatalog(context, api, player, playlist);
    }
  } catch (e) {
    await diagLog('PLAYLIST_COVER_ERROR $e');
    if (!context.mounted) return;
    _toast(context, 'Не удалось изменить обложку');
  }
}

Future<void> _pickCoverFromCatalog(
  BuildContext context,
  YmApi api,
  PlayerController player,
  YmPlaylist playlist,
) async {
  final controller = TextEditingController();
  var albums = <YmAlbum>[];
  var searching = false;
  var error = '';
  StateSetter? setSheetState;

  Future<void> search() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    searching = true;
    error = '';
    setSheetState?.call(() {});
    try {
      final result = await api.searchAll(text);
      albums = result.albums.where((a) => a.coverUri != null).take(24).toList();
      if (albums.isEmpty) error = 'Альбомы с обложкой не найдены';
    } catch (e) {
      error = 'Ошибка поиска: $e';
    }
    searching = false;
    setSheetState?.call(() {});
  }

  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: SpColor.cardHover,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          setSheetState = setState;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * 0.82,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Обложка из каталога',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: 'Альбом или исполнитель',
                        prefixIcon: Icon(Icons.search, size: 20),
                      ),
                      onSubmitted: (_) => search(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: search,
                        icon: const Icon(Icons.search, size: 17),
                        label: const Text('Найти'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (searching)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(color: SpColor.green),
                    )
                  else if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(error, style: const TextStyle(fontSize: 13)),
                    )
                  else
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 120,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: albums.length,
                        itemBuilder: (context, i) {
                          final album = albums[i];
                          return AlbumCard(
                            album: album,
                            width: 110,
                            onTap: () => Navigator.of(sheetContext).pop(
                              'ym:${album.coverUri}',
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  if (picked != null) {
    await player.setPlaylistCover(playlist, picked);
    if (!context.mounted) return;
    _toast(context, 'Обложка обновлена');
  }
}

/// Меню управления плейлистом: обложка, имя, описание, видимость, удаление.
Future<PlaylistActionResult> showPlaylistActions(
  BuildContext context, {
  required YmApi api,
  required PlayerController player,
  required YmPlaylist playlist,
}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: SpColor.cardHover,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: PlaylistCover(
              source: playlistCoverSource(
                playlist,
                player.playlistCover(playlist),
              ),
              size: 44,
            ),
            title: Text(
              playlist.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${playlist.visibilityPublic ? 'Публичный' : 'Приватный'} плейлист',
            ),
          ),
          const Divider(height: 1, color: SpColor.divider),
          ListTile(
            leading: const Icon(Icons.image_outlined, color: SpColor.text),
            title: const Text('Сменить обложку'),
            onTap: () => Navigator.of(sheetContext).pop('cover'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined, color: SpColor.text),
            title: const Text('Переименовать'),
            onTap: () => Navigator.of(sheetContext).pop('rename'),
          ),
          ListTile(
            leading: const Icon(Icons.notes_outlined, color: SpColor.text),
            title: const Text('Описание'),
            subtitle: Text(
              playlist.description.isEmpty ? 'Не задано' : playlist.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => Navigator.of(sheetContext).pop('description'),
          ),
          ListTile(
            leading: Icon(
              playlist.visibilityPublic ? Icons.lock_open : Icons.lock_outline,
              color: SpColor.text,
            ),
            title: Text(
              playlist.visibilityPublic
                  ? 'Сделать приватным'
                  : 'Сделать публичным',
            ),
            onTap: () => Navigator.of(sheetContext).pop('visibility'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Color(0xFFFF8A8A)),
            title: const Text(
              'Удалить плейлист',
              style: TextStyle(color: Color(0xFFFF8A8A)),
            ),
            onTap: () => Navigator.of(sheetContext).pop('delete'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) {
    return const PlaylistActionResult(PlaylistActionOutcome.canceled);
  }

  try {
    switch (action) {
      case 'cover':
        await showPlaylistCoverPicker(
          context,
          api: api,
          player: player,
          playlist: playlist,
        );
        return PlaylistActionResult(
          PlaylistActionOutcome.updated,
          playlist: playlist,
        );
      case 'rename':
        final title = await _askText(
          context,
          title: 'Переименовать плейлист',
          label: 'Название плейлиста',
          value: playlist.title,
          maxLength: 100,
        );
        if (title == null || title.isEmpty) break;
        await api.renamePlaylist(playlist.uid, playlist.kind, title);
        player.bumpLibrary();
        return PlaylistActionResult(
          PlaylistActionOutcome.updated,
          playlist: playlist.copyWith(title: title),
        );
      case 'description':
        final text = await _askText(
          context,
          title: 'Описание плейлиста',
          label: 'О чём этот плейлист',
          value: playlist.description,
        );
        if (text == null) break;
        await api.setPlaylistDescription(playlist.uid, playlist.kind, text);
        player.bumpLibrary();
        return PlaylistActionResult(
          PlaylistActionOutcome.updated,
          playlist: playlist.copyWith(description: text),
        );
      case 'visibility':
        final visible = !playlist.visibilityPublic;
        await api.setPlaylistVisibility(
          playlist.uid,
          playlist.kind,
          visible: visible,
        );
        player.bumpLibrary();
        return PlaylistActionResult(
          PlaylistActionOutcome.updated,
          playlist: playlist.copyWith(visibilityPublic: visible),
        );
      case 'delete':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: SpColor.cardHover,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            title: const Text('Удалить плейлист?'),
            content: Text(
              '«${playlist.title}» будет удалён из вашей коллекции. Треки не будут удалены.',
              style: const TextStyle(color: SpColor.textSecondary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: SpColor.textSecondary,
                ),
                child: const Text('Отмена'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFF6B6B),
                ),
                child: const Text('Удалить'),
              ),
            ],
          ),
        );
        if (confirm != true) break;
        await api.deletePlaylist(playlist.uid, playlist.kind);
        player.bumpLibrary();
        return const PlaylistActionResult(PlaylistActionOutcome.deleted);
    }
  } catch (e) {
    await diagLog('PLAYLIST_ACTION_ERROR $action $e');
    if (!context.mounted) {
      return const PlaylistActionResult(PlaylistActionOutcome.canceled);
    }
    _toast(context, 'Не удалось изменить плейлист');
  }
  return const PlaylistActionResult(PlaylistActionOutcome.canceled);
}
