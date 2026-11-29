import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_list_screen.dart';

/// Полный треклист альбома: все песни в порядке дисков и треков.
class AlbumScreen extends StatelessWidget {
  const AlbumScreen({
    super.key,
    required this.api,
    required this.album,
    required this.player,
  });

  final YmApi api;
  final YmAlbum album;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return TrackListScreen(
      title: album.title,
      subtitle: [
        album.artists,
        if (album.year > 0) '${album.year}',
        if (album.trackCount > 0) '${album.trackCount} треков',
      ].join(' · '),
      label: 'АЛЬБОМ',
      coverUri: album.coverUri,
      load: () => api.albumTracks(album.id),
      player: player,
      actionsBuilder: () => [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SpLikeButton(
            liked: player.isAlbumLiked(album.id),
            tooltip: player.isAlbumLiked(album.id)
                ? 'Убрать альбом из коллекции'
                : 'Добавить альбом в коллекцию',
            onPressed: () => player.toggleAlbumLike(album.id),
          ),
        ),
      ],
    );
  }
}

/// Открывает альбом из поиска, полки или страницы исполнителя.
Future<void> openAlbum(
  BuildContext context, {
  required YmApi api,
  required PlayerController player,
  required YmAlbum album,
}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AlbumScreen(api: api, album: album, player: player),
    ),
  );
}
