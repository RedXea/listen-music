import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../theme.dart';

/// Обложка трека/плейлиста со скруглением как в Spotify.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.url,
    this.size = 48,
    this.radius = 4,
    this.icon = Icons.music_note,
  });

  final String url;
  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      color: SpColor.cardHover,
      child: Icon(icon, size: size * 0.42, color: SpColor.textMuted),
    );
    if (url.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: placeholder,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Строка трека: номер/обложка, название, исполнитель и длительность.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.isCurrent,
    required this.playing,
    required this.onTap,
    this.leadingNumber,
    this.showCover = true,
    this.onArtistTap,
    this.onMore,
  });

  final YmTrack track;
  final bool isCurrent;
  final bool playing;
  final VoidCallback onTap;
  final int? leadingNumber;
  final bool showCover;
  final VoidCallback? onArtistTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final green = isCurrent ? SpColor.green : SpColor.text;
    return Material(
      color: isCurrent
          ? Colors.white.withValues(alpha: 0.03)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Row(
            children: [
              if (leadingNumber != null && !showCover)
                SizedBox(
                  width: 30,
                  child: Center(
                    child: isCurrent
                        ? SpPlayingBars(playing: playing, size: 16)
                        : Text(
                            '$leadingNumber',
                            style: const TextStyle(
                              fontSize: 13,
                              color: SpColor.textSecondary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                  ),
                )
              else
                Stack(
                  children: [
                    CoverArt(url: track.coverUrl('100x100'), size: 44),
                    if (isCurrent)
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Center(
                            child: SpPlayingBars(playing: playing, size: 20),
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: green,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onArtistTap,
                      child: Text(
                        track.artists,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: onArtistTap == null
                              ? SpColor.textSecondary
                              : SpColor.textSecondary.withValues(alpha: 0.95),
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (onArtistTap != null && track.primaryArtist != null) ...[
                const SizedBox(width: 4),
                Icon(Icons.person_outline, size: 15, color: SpColor.textMuted),
              ],
              const SizedBox(width: 8),
              Text(
                fmtDuration(track.duration),
                style: const TextStyle(
                  fontSize: 12,
                  color: SpColor.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (onMore != null) ...[
                const SizedBox(width: 2),
                IconButton(
                  tooltip: 'Ещё',
                  onPressed: onMore,
                  iconSize: 20,
                  visualDensity: VisualDensity.compact,
                  color: SpColor.textSecondary,
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
