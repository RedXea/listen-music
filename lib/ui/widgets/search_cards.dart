import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../theme.dart';
import 'track_tile.dart';

/// Карточка альбома в результатах поиска и на странице исполнителя.
class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.album,
    this.width = 160,
    this.onTap,
  });

  final YmAlbum album;
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final side = width - 20;
    return SizedBox(
      width: width,
      child: SpCard(
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverArt(
              url: album.coverUrl('400x400'),
              size: side,
              radius: 6,
              icon: Icons.album,
            ),
            const SizedBox(height: 9),
            Text(
              album.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: SpColor.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              [
                album.artists,
                if (album.year > 0) '${album.year}',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: SpColor.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка исполнителя: аватар, имя и число альбомов.
class ArtistCard extends StatelessWidget {
  const ArtistCard({
    super.key,
    required this.artist,
    this.width = 168,
    this.onTap,
  });

  final YmArtist artist;
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: SpCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            CoverArt(
              url: artist.coverUrl('200x200'),
              size: 56,
              radius: 100,
              icon: Icons.person,
            ),
            const SizedBox(height: 10),
            Text(
              artist.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: SpColor.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              artist.albumCount > 0
                  ? '${artist.albumCount} альбомов'
                  : 'Исполнитель',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: SpColor.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
