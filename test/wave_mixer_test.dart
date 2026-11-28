import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/models.dart';
import 'package:yandex_music_player/core/wave_history.dart';
import 'package:yandex_music_player/core/wave_mixer.dart';
import 'package:yandex_music_player/core/ym_api.dart';

YmTrack _track(int id, int albumId, String artist) => YmTrack(
  id: id,
  albumId: albumId,
  title: 'Track $id',
  artists: artist,
  durationMs: 180000,
);

class FakeHistory extends WaveHistory {
  final List<String> ids = <String>[];
  final Set<String> set = <String>{};

  @override
  Future<void> ensureLoaded() async {}

  @override
  bool contains(String id) => set.contains(id);

  @override
  List<String> exclude({int limit = WaveHistory.excludeLimit}) {
    if (ids.length <= limit) return List<String>.of(ids);
    return ids.sublist(ids.length - limit);
  }

  @override
  Future<void> remember(Iterable<String> newIds) async {
    for (final id in newIds) {
      set.add(id);
      ids.remove(id);
      ids.add(id);
    }
  }
}

class FakeApi extends YmApi {
  FakeApi() : super('fake-token');

  /// Rotor каждый раз отдаёт один и тот же набор — проверяем, что миксер
  /// не повторяет его, а добирает остаток из новинок.
  final List<YmTrack> rotor = List<YmTrack>.generate(
    12,
    (i) => _track(1000 + i, 9000 + i, 'Rotor $i'),
  );

  final Map<int, List<YmTrack>> albums = <int, List<YmTrack>>{
    for (var a = 0; a < 40; a++)
      a: List<YmTrack>.generate(
        4,
        (i) => _track(20000 + a * 10 + i, 5000 + a, 'Release $a'),
      ),
  };

  @override
  Future<YmWaveBatch> waveStart({
    int target = 20,
    int maxRounds = 2,
    Iterable<String> exclude = const [],
    bool Function(YmTrack track)? keep,
    List<String> seeds = const [],
  }) async => YmWaveBatch(sessionId: 'session', tracks: rotor);

  @override
  Future<YmWaveBatch> waveContinue(
    String sessionId, {
    Iterable<String> queue = const [],
    int target = 10,
    int maxRounds = 2,
    bool Function(YmTrack track)? keep,
  }) async => YmWaveBatch(sessionId: sessionId, tracks: const <YmTrack>[]);

  @override
  Future<List<int>> newReleaseAlbumIds({int limit = 100}) async =>
      albums.keys.toList();

  @override
  Future<List<YmTrack>> albumTracks(int albumId) async =>
      albums[albumId] ?? const <YmTrack>[];

  @override
  Future<List<YmTrack>> similarTracks(YmTrack track) async =>
      const <YmTrack>[];
}

void main() {
  test('поток не повторяет треки и не отдаёт больше двух треков альбома',
      () async {
    final api = FakeApi();
    final history = FakeHistory();
    final mixer = WaveMixer(api: api, history: history);

    final played = <String>{};
    final queue = <String>[];
    for (var batchNo = 0; batchNo < 5; batchNo++) {
      final batch = await mixer.next(
        sessionId: batchNo == 0 ? null : 'session',
        exclude: <String>{...played, ...queue},
        keep: (track) => true,
        target: 12,
      );

      expect(batch.tracks.length, 12, reason: 'партия $batchNo');
      final keys = batch.tracks.map((t) => t.trackId).toList();
      expect(keys.toSet().length, keys.length, reason: 'дубли внутри партии');

      for (final key in keys) {
        expect(played.contains(key), isFalse, reason: 'повтор $key');
        played.add(key);
      }

      final perAlbum = <int, int>{};
      for (final track in batch.tracks) {
        perAlbum[track.albumId!] = (perAlbum[track.albumId!] ?? 0) + 1;
      }
      expect(
        perAlbum.values.every((count) => count <= 2),
        isTrue,
        reason: 'больше двух треков одного альбома: $perAlbum',
      );

      queue.addAll(keys);
      await history.remember(keys);
    }

    expect(played.length, 60);
  });
}
