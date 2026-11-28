import 'dart:async';
import 'dart:math' as math;

import 'diag.dart';
import 'models.dart';
import 'wave_history.dart';
import 'ym_api.dart';

/// Собирает «Мой поток» сразу из нескольких источников.
///
/// Раньше поток зависел только от Rotor-сессии: сервер отдаёт по 5 треков
/// за запрос, и на активной истории выборка быстро «замыкается» — одни и те
/// же треки приходят снова и снова. Здесь к Rotor добавляются:
///
/// * похожие треки текущего трека (`/tracks/{id}/similar`) — самый щедрый
///   источник свежих исполнителей;
/// * треки из блока «Новинки» лендинга — реальные релизы, которых нет
///   в истории.
///
/// Все источники перемешиваются по кругу, поэтому в каждой следующей партии
/// есть и знакомый почерк, и новинки. Новинки кэшируются, чтобы не дёргать
/// лендинг и по 10 альбомов на каждую партию.
class WaveMixer {
  WaveMixer({required this.api, required this.history});

  final YmApi api;
  final WaveHistory history;

  static const Duration _releasesTtl = Duration(minutes: 20);
  static const Duration _similarTtl = Duration(minutes: 30);

  final List<YmTrack> _releasePool = <YmTrack>[];
  final Map<int, List<YmTrack>> _albumCache = <int, List<YmTrack>>{};
  List<int> _releaseIds = <int>[];
  int _releaseCursor = 0;
  DateTime? _releaseIdsAt;
  DateTime? _releasesAt;
  Future<void>? _releasesLoading;

  final Map<String, DateTime> _similarAt = <String, DateTime>{};

  static String _artistKey(YmTrack track) => track.artists.toLowerCase().trim();

  static String _albumKey(YmTrack track) => track.albumId == null
      ? 'track:${track.id}'
      : 'album:${track.albumId}';

  /// Новая партия «Моего потока».
  ///
  /// [sessionId] — текущая Rotor-сессия (null — начало потока).
  /// [exclude] — треки, которые уже звучали или стоят в очереди.
  /// [anchors] — треки для поиска похожих (обычно текущий и предыдущий).
  Future<YmWaveBatch> next({
    String? sessionId,
    required Iterable<String> exclude,
    required bool Function(YmTrack track) keep,
    List<String> seeds = const [],
    int target = 12,
    List<YmTrack> anchors = const [],
    int maxRounds = 3,
  }) async {
    if (target <= 0) {
      return YmWaveBatch(sessionId: sessionId, tracks: const <YmTrack>[]);
    }
    await history.ensureLoaded();
    // История первой, очередь потока — в конце: серверу уходит хвост,
    // и в нём должны быть самые свежие id (те, что играют сейчас).
    final blocked = <String>{...history.exclude(), ...exclude};

    final results = await Future.wait<Object>([
      _rotor(
        sessionId: sessionId,
        blocked: blocked,
        keep: keep,
        seeds: seeds,
        target: math.min(target, 8),
        maxRounds: maxRounds,
      ),
      _releases(blocked, keep, want: target),
      _similar(anchors, blocked, keep),
    ]);

    var rotor = results[0] as YmWaveBatch;
    final releases = results[1] as List<YmTrack>;
    final similar = results[2] as List<YmTrack>;

    // Сессия исчерпала себя — открываем новую, не теряя партию.
    if (rotor.tracks.isEmpty && (sessionId != null || rotor.terminated)) {
      final retry = await _rotor(
        sessionId: null,
        blocked: {...blocked, ...similar.map((t) => t.trackId)},
        keep: keep,
        seeds: seeds,
        target: math.min(target, 8),
        maxRounds: maxRounds,
      );
      if (retry.tracks.isNotEmpty) {
        rotor = retry;
      } else if (rotor.sessionId == null) {
        rotor = retry;
      }
    }

    final pools = <List<YmTrack>>[
      List<YmTrack>.of(rotor.tracks),
      List<YmTrack>.of(similar),
      List<YmTrack>.of(releases),
    ];
    final used = <String>{...blocked};
    final picked = <YmTrack>[];
    final perArtist = <String, int>{};
    final perAlbum = <String, int>{};

    bool takeFrom(
      List<YmTrack> pool, {
      bool soft = true,
      int maxPerArtist = 2,
      int maxPerAlbum = 2,
    }) {
      var idx = -1;
      for (var i = 0; i < pool.length; i++) {
        final track = pool[i];
        if (used.contains(track.trackId)) continue;
        if (soft && !keep(track)) {
          used.add(track.trackId);
          continue;
        }
        if (soft) {
          // Не больше двух треков одного исполнителя и альбома в партии —
          // иначе Rotor подсовывает «пачку» одного артиста.
          if ((perArtist[_artistKey(track)] ?? 0) >= maxPerArtist) continue;
          if ((perAlbum[_albumKey(track)] ?? 0) >= maxPerAlbum) continue;
        }
        idx = i;
        break;
      }
      if (idx < 0) return false;
      final track = pool.removeAt(idx);
      used.add(track.trackId);
      picked.add(track);
      perArtist[_artistKey(track)] = (perArtist[_artistKey(track)] ?? 0) + 1;
      perAlbum[_albumKey(track)] = (perAlbum[_albumKey(track)] ?? 0) + 1;
      return true;
    }

    // Новинка — второй трек партии: пользователь слышит релиз почти сразу.
    const pattern = <int>[0, 2, 1, 0, 0, 2, 0, 1, 0, 2];
    var step = 0;
    while (picked.length < target && step < target * 8) {
      final pool = pools[pattern[step % pattern.length]];
      step++;
      if (!takeFrom(pool)) {
        // В этом источнике не осталось подходящих — пробуем остальные.
        for (final other in pools) {
          if (identical(other, pool)) continue;
          if (takeFrom(other)) break;
        }
      }
    }
    // Добираем остаток из любого источника, если квоты не сошлись:
    // сначала сохраняем разнообразие альбомов, и только в крайнем случае
    // разрешаем больше двух треков одного альбома.
    if (picked.length < target) {
      for (final pool in pools) {
        while (picked.length < target &&
            takeFrom(pool, soft: false, maxPerAlbum: 2)) {}
        if (picked.length >= target) break;
      }
    }
    if (picked.length < target) {
      for (final pool in pools) {
        while (picked.length < target && takeFrom(pool, soft: false)) {}
        if (picked.length >= target) break;
      }
    }

    await diagLog(
      'WAVE_MIX rotor=${rotor.tracks.length} similar=${similar.length} '
      'releases=${releases.length} picked=${picked.length}',
    );

    return YmWaveBatch(
      // Исчерпанную сессию не возвращаем: следующая партия начнёт новую.
      sessionId: rotor.terminated ? null : (rotor.sessionId ?? sessionId),
      batchId: rotor.batchId,
      tracks: picked,
      terminated: rotor.terminated,
    );
  }

  Future<YmWaveBatch> _rotor({
    required String? sessionId,
    required Set<String> blocked,
    required bool Function(YmTrack track) keep,
    required List<String> seeds,
    required int target,
    required int maxRounds,
  }) async {
    try {
      if (sessionId == null) {
        return await api.waveStart(
          target: target,
          maxRounds: maxRounds,
          exclude: blocked.toList(),
          keep: keep,
          seeds: seeds,
        );
      }
      return await api.waveContinue(
        sessionId,
        queue: blocked.toList(),
        target: target,
        maxRounds: maxRounds,
        keep: keep,
      );
    } catch (e) {
      await diagLog('WAVE_MIX_ROTOR_ERROR $e');
      return YmWaveBatch(sessionId: sessionId, tracks: const <YmTrack>[]);
    }
  }

  Future<List<YmTrack>> _similar(
    List<YmTrack> anchors,
    Set<String> blocked,
    bool Function(YmTrack track) keep,
  ) async {
    if (anchors.isEmpty) return const <YmTrack>[];
    final now = DateTime.now();
    final jobs = <Future<List<YmTrack>>>[];
    for (final anchor in anchors.take(2)) {
      final fetchedAt = _similarAt[anchor.trackId];
      if (fetchedAt != null && now.difference(fetchedAt) < _similarTtl) {
        continue;
      }
      _similarAt[anchor.trackId] = now;
      jobs.add(api.similarTracks(anchor));
    }
    if (jobs.isEmpty) return const <YmTrack>[];
    final batches = await Future.wait(jobs);
    final out = <YmTrack>[];
    final seen = <String>{...blocked};
    for (final batch in batches) {
      for (final track in batch) {
        if (!seen.add(track.trackId)) continue;
        if (!keep(track)) continue;
        out.add(track);
      }
    }
    out.shuffle(math.Random(now.millisecondsSinceEpoch));
    return out;
  }

  Future<List<YmTrack>> _releases(
    Set<String> blocked,
    bool Function(YmTrack track) keep, {
    int want = 12,
  }) async {
    final out = <YmTrack>[];
    final seen = <String>{...blocked};
    final perAlbum = <String, int>{};
    // Новинки нужны не «сколько получится», а до нужного размера партии:
    // если в текущей порции альбомов почти всё уже звучало, сразу берём
    // следующую порцию — иначе поток останется без релизов.
    for (var attempt = 0; attempt < 4; attempt++) {
      if (attempt > 0) _releasesAt = null;
      await _ensureReleases();
      for (final track in _releasePool) {
        if (out.length >= want) break;
        if (!seen.add(track.trackId)) continue;
        if (!keep(track)) continue;
        // Не больше двух треков одного альбома в партии: иначе один
        // свежий альбом занимает весь поток.
        final album = _albumKey(track);
        if ((perAlbum[album] ?? 0) >= 2) continue;
        perAlbum[album] = (perAlbum[album] ?? 0) + 1;
        out.add(track);
      }
      if (out.length >= want) break;
    }
    // Пул выбран до конца — в следующий раз перечитаем лендинг, там уже
    // могут быть другие релизы.
    if (out.isEmpty && _releasePool.isNotEmpty) _releasesAt = null;
    return out;
  }

  Future<void> _ensureReleases() {
    final now = DateTime.now();
    final fresh =
        _releasesAt != null && now.difference(_releasesAt!) < _releasesTtl;
    if (fresh) return Future<void>.value();
    final pending = _releasesLoading;
    if (pending != null) return pending;
    final future = _loadReleases();
    _releasesLoading = future;
    return future.whenComplete(() {
      if (identical(_releasesLoading, future)) _releasesLoading = null;
    });
  }

  Future<void> _loadReleases() async {
    _releasesAt = DateTime.now();
    try {
      final now = DateTime.now();
      final idsStale =
          _releaseIdsAt == null ||
          now.difference(_releaseIdsAt!) > const Duration(hours: 1);
      if (_releaseIds.isEmpty || idsStale) {
        final firstLoad = _releaseIds.isEmpty;
        _releaseIds = await api.newReleaseAlbumIds();
        if (_releaseIds.isEmpty) {
          final albums = await api.newReleaseAlbums(limit: 20);
          _releaseIds = albums.map((album) => album.id).toList();
        }
        // При запуске приложения начинаем с разного места списка, чтобы
        // каждая сессия открывала свои релизы, а не одни и те же первые 20.
        if (firstLoad && _releaseIds.isNotEmpty) {
          _releaseCursor = math.Random().nextInt(
            math.min(24, _releaseIds.length),
          );
        }
        _releaseIdsAt = now;
      }
      if (_releaseIds.isEmpty) return;

      final total = _releaseIds.length;
      const perRefresh = 24;
      final wanted = math.min(perRefresh, total);
      final ids = <int>[];
      for (var i = 0; i < wanted; i++) {
        final id = _releaseIds[(_releaseCursor + i) % total];
        if (!_albumCache.containsKey(id)) ids.add(id);
      }
      _releaseCursor = (_releaseCursor + wanted) % total;
      if (ids.isEmpty) {
        // Всё, что есть в лендинге, уже закэшировано — новые релизы
        // появятся только после обновления списка.
        return;
      }

      final fetched = <YmTrack>[];
      for (var i = 0; i < ids.length; i += 6) {
        final chunk = ids.sublist(i, math.min(i + 6, ids.length));
        final batches = await Future.wait(
          chunk.map((id) async {
            try {
              final tracks = await api.albumTracks(id);
              _albumCache[id] = tracks;
              return tracks;
            } catch (e) {
              unawaited(diagLog('WAVE_MIX_ALBUM_ERROR $id $e'));
              _albumCache[id] = const <YmTrack>[];
              return const <YmTrack>[];
            }
          }),
        );
        for (final batch in batches) {
          fetched.addAll(batch);
        }
      }

      final seen = <String>{for (final track in _releasePool) track.trackId};
      for (final track in fetched) {
        if (seen.add(track.trackId)) _releasePool.add(track);
      }
      if (_releasePool.length > 400) {
        _releasePool.removeRange(0, _releasePool.length - 400);
      }
      if (_albumCache.length > 500) _albumCache.clear();
      await diagLog(
        'WAVE_MIX_RELEASES ids=$total albums=${ids.length} '
        'tracks=${fetched.length} pool=${_releasePool.length}',
      );
    } catch (e) {
      await diagLog('WAVE_MIX_RELEASES_ERROR $e');
    }
  }
}
