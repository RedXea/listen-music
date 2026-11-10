import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'track_list_screen.dart';

/// Все треки исполнителя.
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
