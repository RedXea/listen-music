import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'track_list_screen.dart';

/// Экран «Похожие треки» по выбранному треку.
///
/// Сервер сначала отдаёт родную подборку Яндекса, а если её нет —
/// [YmApi.similarTracks] подстраховывается поиском по исполнителю.
class SimilarTracksScreen extends StatelessWidget {
  const SimilarTracksScreen({
    super.key,
    required this.api,
    required this.player,
    required this.track,
  });

  final YmApi api;
  final PlayerController player;
  final YmTrack track;

  @override
  Widget build(BuildContext context) {
    return TrackListScreen(
      title: 'Похожие треки',
      subtitle: '${track.title} — ${track.artists}',
      label: 'ПОХОЖИЕ',
      icon: Icons.auto_awesome,
      coverUri: track.coverUri,
      emptyLabel: 'Похожих треков не нашлось',
      load: () => api.similarTracks(track),
      player: player,
    );
  }
}

Route<void> similarTracksRoute({
  required YmApi api,
  required PlayerController player,
  required YmTrack track,
}) {
  return MaterialPageRoute<void>(
    builder: (_) => SimilarTracksScreen(api: api, player: player, track: track),
  );
}

/// Открывает подборку поверх текущего экрана.
Future<void> openSimilarTracks(
  BuildContext context, {
  required YmApi api,
  required PlayerController player,
  required YmTrack track,
}) {
  return Navigator.of(context)
      .push(similarTracksRoute(api: api, player: player, track: track));
}
