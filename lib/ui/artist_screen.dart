import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'album_screen.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_list_screen.dart';
import 'widgets/search_cards.dart';

/// Все альбомы и все треки исполнителя на одной странице.
class ArtistScreen extends StatelessWidget {
  const ArtistScreen({
    super.key,
    required this.api,
    required this.artist,
    required this.player,
  });

  final YmApi api;
  final YmArtist artist;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return TrackListScreen(
      title: artist.name,
      label: 'ИСПОЛНИТЕЛЬ',
      icon: Icons.person,
      load: () => api.artistTracks(artist.id),
      player: player,
      actionsBuilder: () => [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SpLikeButton(
            liked: player.isArtistLiked(artist.id),
            tooltip: player.isArtistLiked(artist.id)
                ? 'Убрать исполнителя из коллекции'
                : 'Добавить исполнителя в коллекцию',
            onPressed: () => player.toggleArtistLike(artist.id),
          ),
        ),
      ],
      extraSlivers: () => [
        _ArtistAlbumsSliver(api: api, artist: artist, player: player),
      ],
    );
  }
}

/// Альбомы загружаются отдельно и вставляются над общим списком треков:
/// по альбому можно открыть полный треклист, а ниже сразу все песни.
class _ArtistAlbumsSliver extends StatefulWidget {
  const _ArtistAlbumsSliver({
    required this.api,
    required this.artist,
    required this.player,
  });

  final YmApi api;
  final YmArtist artist;
  final PlayerController player;

  @override
  State<_ArtistAlbumsSliver> createState() => _ArtistAlbumsSliverState();
}

class _ArtistAlbumsSliverState extends State<_ArtistAlbumsSliver> {
  late final Future<List<YmAlbum>> _future =
      widget.api.artistAlbums(widget.artist.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<YmAlbum>>(
      future: _future,
      builder: (context, snap) {
        final albums = snap.data ?? const <YmAlbum>[];
        if (albums.isEmpty) return const SliverToBoxAdapter(child: SizedBox());
        return SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Альбомы',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${albums.length}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    const gap = 12.0;
                    const minWidth = 148.0;
                    final cols = ((box.maxWidth + gap) / (minWidth + gap))
                        .floor()
                        .clamp(1, 6);
                    final width = (box.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final album in albums)
                          AlbumCard(
                            album: album,
                            width: width,
                            onTap: () => openAlbum(
                              context,
                              api: widget.api,
                              player: widget.player,
                              album: album,
                            ),
                          ),
                      ],
                    );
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

/// Открывает экран исполнителя, если он известен.
Future<void> openArtist(
  BuildContext context, {
  required YmApi api,
  required PlayerController player,
  required YmArtist? artist,
}) async {
  if (artist == null) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ArtistScreen(api: api, artist: artist, player: player),
    ),
  );
}
