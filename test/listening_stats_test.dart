import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/genres.dart';
import 'package:yandex_music_player/core/listening_stats.dart';
import 'package:yandex_music_player/core/models.dart';

YmTrack _track(
  String title, {
  String artists = 'Artist',
  String? genre,
  int albumId = 1,
}) => YmTrack(
  id: title.hashCode,
  albumId: albumId,
  title: title,
  artists: artists,
  durationMs: 180000,
  genre: genre,
);

ListenEvent _event({
  required String id,
  String artists = 'Artist',
  String? genre,
  int seconds = 60,
  DateTime? startedAt,
}) => ListenEvent(
  trackId: id,
  title: id,
  artists: artists,
  genre: genre,
  durationMs: 180000,
  startedAt: startedAt ?? DateTime.now(),
  seconds: seconds,
);

void main() {
  group('ListeningStats', () {
    test('агрегирует жанры, исполнителей и треки по времени', () {
      final stats = ListeningStats(
        events: [
          _event(id: '1', artists: 'A', genre: 'electronics', seconds: 120),
          _event(id: '1', artists: 'A', genre: 'electronics', seconds: 60),
          _event(id: '2', artists: 'B', genre: 'rusrap', seconds: 60),
        ],
      );

      final summary = stats.summary();
      expect(summary.plays, 3);
      expect(summary.totalSeconds, 240);
      expect(summary.uniqueTracks, 2);
      expect(summary.uniqueArtists, 2);

      expect(summary.topGenre?.label, 'Электроника');
      expect(summary.topGenre?.seconds, 180);
      expect(summary.share(summary.topGenre!.weight), closeTo(0.75, 0.001));

      expect(summary.topArtist?.name, 'A');
      expect(summary.tracks.first.event.trackId, '1');
      expect(summary.tracks.first.plays, 2);
    });

    test('старт без прослушанных секунд всё равно учитывается', () {
      final stats = ListeningStats(
        events: [_event(id: '1', genre: 'pop', seconds: 0)],
      );

      final summary = stats.summary();
      expect(summary.plays, 1);
      expect(summary.totalSeconds, 0);
      expect(summary.totalWeight, 1);
      expect(summary.topGenre?.label, 'Поп');
    });

    test('период отсекает старые прослушивания', () {
      final now = DateTime.now();
      final stats = ListeningStats(
        events: [
          _event(id: 'new', seconds: 30, startedAt: now),
          _event(
            id: 'old',
            seconds: 90,
            startedAt: now.subtract(const Duration(days: 20)),
          ),
        ],
      );

      final week = stats.summary(window: const Duration(days: 7));
      expect(week.plays, 1);
      expect(week.totalSeconds, 30);
      expect(stats.summary().plays, 2);
    });

    test('сохраняет и читает события из файла', () async {
      final dir = await Directory.systemTemp.createTemp('listen_stats_');
      final file = File('${dir.path}/stats.json');
      try {
        final stats = ListeningStats(file: file);
        final session = stats.begin(_track('Track', genre: 'dance'));
        session.finish(seconds: 42);
        await stats.flush();

        final restored = ListeningStats(file: file);
        await restored.ensureLoaded();
        expect(restored.trackCount, 1);
        final summary = restored.summary();
        expect(summary.plays, 1);
        expect(summary.totalSeconds, 42);
        expect(summary.topGenre?.label, 'Танцевальная');
      } finally {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
  });

  group('Альбомы', () {
    test('альбом лендинга разбирается и отдаёт обложку', () {
      final album = albumFromJson({
        'id': 44620083,
        'title': 'Нас не догонят',
        'year': 2026,
        'trackCount': 1,
        'genre': 'dance',
        'coverUri': 'avatars.yandex.net/get-music-content/1/a/%%',
        'artists': [
          {'id': 1, 'name': 'Артем Пора Домой'},
          {'id': 2, 'name': 't.A.T.u.'},
        ],
      });
      expect(album, isNotNull);
      expect(album!.title, 'Нас не догонят');
      expect(album.artists, 'Артем Пора Домой, t.A.T.u.');
      expect(album.year, 2026);
      expect(album.genre, 'dance');
      expect(
        album.coverUrl('400x400'),
        'https://avatars.yandex.net/get-music-content/1/a/400x400',
      );
    });
  });

  group('Жанры', () {
    test('жанр берётся из альбома, если у трека его нет', () {
      final track = trackFromJson({
        'id': 1,
        'title': 'Song',
        'durationMs': 1000,
        'artists': [
          {'id': 7, 'name': 'Artist'},
        ],
        'albums': [
          {'id': 10, 'genre': 'electronics'},
        ],
      });
      expect(track?.genre, 'electronics');
      expect(Genres.label(track?.genre), 'Электроника');
    });

    test('неизвестный жанр превращается в аккуратную подпись', () {
      expect(Genres.label('deep-house'), 'Deep house');
      expect(Genres.label(null), 'Без жанра');
      expect(Genres.label('rusrap'), 'Русский рэп');
    });
  });
}
