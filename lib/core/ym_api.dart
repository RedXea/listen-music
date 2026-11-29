import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'diag.dart';
import 'models.dart';

class YmApiException implements Exception {
  final int status;
  final String message;
  YmApiException(this.status, this.message);
  @override
  String toString() => 'YmApiException($status): $message';
}

class YmApi {
  static const String base = 'https://api.music.yandex.net';
  static const String _salt = 'XGRlBW9FXlekgbPrRHuSiA';

  /// Сколько последних треков отправлять Rotor-сессии в `queue`.
  ///
  /// Если очередь разрастается до сотен id, сервер почти перестаёт выдавать
  /// новинки (проверено: при 300+ id партия приходит пустой). Клиент всё
  /// равно отсеивает повторы сам, поэтому серверу достаточно хвоста.
  static const int _queueLimit = 100;

  static List<String> _queueTail(Iterable<String> ids) {
    final list = ids.toList();
    if (list.length <= _queueLimit) return list;
    return list.sublist(list.length - _queueLimit);
  }

  final String token;

  /// Один клиент на всё приложение: keep-alive заметно ускоряет серию
  /// запросов (сессия потока, download-info + XML, поиск похожих).
  final http.Client _client = http.Client();

  /// Жанры альбомов, уже запрошенные на этом устройстве.
  final Map<int, String?> _albumGenres = <int, String?>{};

  YmApi(this.token);

  Map<String, String> get _headers => {
    'Authorization': 'OAuth $token',
    'X-Yandex-Music-Client': 'YandexMusicAndroid/24023621',
    'Accept-Language': 'ru',
    'User-Agent': 'Yandex-Music-API',
  };

  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final uri = Uri.parse('$base$path').replace(queryParameters: query);
    final resp = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      await diagLog(
        'API ${resp.statusCode} $path ${resp.body.length > 200 ? resp.body.substring(0, 200) : resp.body}',
      );
      throw YmApiException(resp.statusCode, 'HTTP ${resp.statusCode}');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  Future<dynamic> _post(String path, Map<String, String> body) async {
    final resp = await _client
        .post(Uri.parse('$base$path'), headers: _headers, body: body)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      await diagLog(
        'API ${resp.statusCode} POST $path ${resp.body.length > 200 ? resp.body.substring(0, 200) : resp.body}',
      );
      throw YmApiException(resp.statusCode, 'HTTP ${resp.statusCode}');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  Future<dynamic> _postJson(String path, Map<String, dynamic> body) async {
    final resp = await _client
        .post(
          Uri.parse('$base$path'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      await diagLog(
        'API ${resp.statusCode} POST $path ${resp.body.length > 200 ? resp.body.substring(0, 200) : resp.body}',
      );
      throw YmApiException(resp.statusCode, 'HTTP ${resp.statusCode}');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  Future<void> likeTrack(int uid, YmTrack track) async {
    await _post('/users/$uid/likes/tracks/add-multiple', {
      'track-ids': track.trackId,
    });
  }

  Future<void> unlikeTrack(int uid, YmTrack track) async {
    await _post('/users/$uid/likes/tracks/remove', {
      'track-ids': track.trackId,
    });
  }

  Future<void> dislikeTrack(int uid, YmTrack track) async {
    await _post('/users/$uid/dislikes/tracks/add-multiple', {
      'track-ids': track.trackId,
    });
  }

  /// Универсальный лайк для альбомов, исполнителей и плейлистов.
  /// У движка один формат: `<type>-ids` и `add-multiple`/`remove`.
  Future<void> _setLike(
    String type,
    int uid,
    int id, {
    required bool liked,
  }) async {
    await _post(
      '/users/$uid/likes/${type}s/${liked ? 'add-multiple' : 'remove'}',
      {'$type-ids': id.toString()},
    );
  }

  Future<void> setAlbumLiked(int uid, int albumId, {required bool liked}) =>
      _setLike('album', uid, albumId, liked: liked);

  Future<void> setArtistLiked(int uid, int artistId, {required bool liked}) =>
      _setLike('artist', uid, artistId, liked: liked);

  /// Текст песни (TEXT). Возвращает null, если текста нет.
  Future<String?> lyrics(YmTrack track) async {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final mac = Hmac(sha256, utf8.encode('p93jhgh689SBReK6ghtw62'));
    final sign = base64.encode(
      mac.convert(utf8.encode('${track.id}$ts')).bytes,
    );
    final j = await _get('/tracks/${track.id}/lyrics', {
      'format': 'TEXT',
      'timeStamp': '$ts',
      'sign': sign,
    });
    final url = j['result']?['downloadUrl']?.toString();
    if (url == null || url.isEmpty) return null;
    final resp = await _client
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) return null;
    final text = utf8.decode(resp.bodyBytes).trim();
    return text.isEmpty ? null : text;
  }

  Future<YmAccount> account() async {
    final j = await _get('/account/status');
    final a = (j['result']?['account'] ?? const {}) as Map<String, dynamic>;
    final login = (a['login'] ?? a['uid'] ?? '').toString();
    return YmAccount(
      login: login,
      uid: int.tryParse('${a['uid'] ?? 0}') ?? 0,
      displayName: (a['displayName'] ?? a['login'] ?? login).toString(),
    );
  }

  Future<List<YmPlaylist>> playlists(String login, int uid) async {
    dynamic j;
    try {
      j = await _get('/users/$uid/playlists/list');
    } catch (_) {
      j = await _get('/users/$login/playlists/list');
    }
    final list = (j['result'] ?? const []) as List;
    final out = <YmPlaylist>[];
    for (final item in list) {
      if (item is! Map) continue;
      final p = item['playlist'] is Map ? item['playlist'] as Map : item;
      final owner = (p['owner'] ?? const {}) as Map;
      final kind = int.tryParse('${p['kind'] ?? 0}') ?? 0;
      if (kind == 0) continue;
      final title = (p['title'] ?? 'Плейлист').toString();
      // У приложения нет радио — служебные радио-подборки не показываем.
      if (RegExp(r'радио|radio', caseSensitive: false).hasMatch(title)) {
        continue;
      }
      final cover = (p['cover'] ?? const {}) as Map;
      out.add(
        YmPlaylist(
          uid: int.tryParse('${owner['uid'] ?? uid}') ?? uid,
          kind: kind,
          title: title,
          trackCount: int.tryParse('${p['trackCount'] ?? 0}') ?? 0,
          coverUri: cover['uri']?.toString(),
          visibilityPublic: '${p['visibility'] ?? 'public'}' != 'private',
          description: (p['description'] ?? '').toString(),
        ),
      );
    }
    return out;
  }

  /// Полки главной: новинки, чарт и популярные плейлисты из `/landing3`.
  Future<YmHomeShelves> homeShelves() async {
    final j = await _get('/landing3', {
      'blocks': 'new-releases,chart,new-playlists',
    });
    final result = (j['result'] ?? const {}) as Map;
    final blocks = (result['blocks'] ?? const []) as List;
    final albums = <YmAlbum>[];
    final chart = <YmTrack>[];
    final playlists = <YmPlaylist>[];
    for (final block in blocks) {
      if (block is! Map) continue;
      final type = block['type'];
      final entities = block['entities'];
      if (entities is! List) continue;
      for (final entity in entities) {
        if (entity is! Map) continue;
        final data = entity['data'];
        if (data is! Map) continue;
        final map = data.cast<String, dynamic>();
        switch (type) {
          case 'new-releases':
            final album = albumFromJson(map);
            if (album != null) albums.add(album);
            break;
          case 'chart':
            final track = trackFromJson(map);
            if (track != null) chart.add(track);
            break;
          case 'new-playlists':
            final kind = int.tryParse('${map['kind'] ?? 0}') ?? 0;
            if (kind == 0) continue;
            final cover = map['cover'] is Map ? map['cover'] as Map : const {};
            final owner = map['owner'] is Map ? map['owner'] as Map : const {};
            playlists.add(
              YmPlaylist(
                uid: int.tryParse('${owner['uid'] ?? map['uid'] ?? 0}') ?? 0,
                kind: kind,
                title: (map['title'] ?? 'Плейлист').toString(),
                trackCount: int.tryParse('${map['trackCount'] ?? 0}') ?? 0,
                coverUri: cover['uri']?.toString(),
              ),
            );
            break;
        }
      }
    }
    return YmHomeShelves(
      newReleases: albums,
      chart: chart,
      popularPlaylists: playlists,
    );
  }

  /// Id альбомов из блока «Все новинки» лендинга.
  ///
  /// `/landing3/new-releases` отдаёт до 100 свежих альбомов и синглов —
  /// гораздо больше, чем компактная полка главной. Id идут от новых к
  /// старым, поэтому из них удобно собирать ротацию рекомендаций.
  Future<List<int>> newReleaseAlbumIds({int limit = 100}) async {
    final j = await _get('/landing3/new-releases');
    final result = (j['result'] ?? const {}) as Map;
    final list = (result['newReleases'] ?? const []) as List;
    final out = <int>[];
    for (final item in list) {
      if (item is int) {
        out.add(item);
      } else if (item is Map) {
        final data = item['data'];
        final id = data is Map ? data['id'] : item['id'];
        final parsed = int.tryParse('$id');
        if (parsed != null) out.add(parsed);
      }
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Свежие альбомы и синглы из блока «Новинки» лендинга.
  ///
  /// Используется не только полкой на главной, но и подмешиванием в «Мой
  /// поток»: Rotor почти не предлагает релизы сам, поэтому новинки берём
  /// из лендинга напрямую.
  Future<List<YmAlbum>> newReleaseAlbums({int limit = 14}) async {
    final j = await _get('/landing3', {'blocks': 'new-releases'});
    final result = (j['result'] ?? const {}) as Map;
    final blocks = (result['blocks'] ?? const []) as List;
    final out = <YmAlbum>[];
    for (final block in blocks) {
      if (block is! Map || block['type'] != 'new-releases') continue;
      final entities = block['entities'];
      if (entities is! List) continue;
      for (final entity in entities) {
        if (entity is! Map) continue;
        final data = entity['data'];
        if (data is! Map) continue;
        final album = albumFromJson(data.cast<String, dynamic>());
        if (album != null) out.add(album);
        if (out.length >= limit) return out;
      }
    }
    return out;
  }

  /// Все треки альбома по порядку.
  Future<List<YmTrack>> albumTracks(int albumId) async {
    final j = await _get('/albums/$albumId/with-tracks');
    final result = j['result'];
    final volumes = result is Map ? result['volumes'] : null;
    final out = <YmTrack>[];
    if (volumes is List) {
      for (final volume in volumes) {
        if (volume is! List) continue;
        for (final item in volume) {
          if (item is! Map) continue;
          final track = trackFromJson(item.cast<String, dynamic>());
          if (track != null && track.id != 0) out.add(track);
        }
      }
    }
    return out;
  }

  /// Жанр альбома по его id. Результат кэшируется на время сеанса.
  ///
  /// В ответах поиска и потока жанр обычно уже есть в `albums[].genre`,
  /// но у старых треков и плейлистов он иногда отсутствует — тогда
  /// подгружаем его один раз здесь.
  Future<String?> albumGenre(int albumId) async {
    if (_albumGenres.containsKey(albumId)) return _albumGenres[albumId];
    try {
      final j = await _get('/albums/$albumId');
      final result = j['result'];
      final genre = result is Map ? result['genre']?.toString() : null;
      _albumGenres[albumId] = genre;
      return genre;
    } catch (e) {
      _albumGenres[albumId] = null;
      await diagLog('ALBUM_GENRE_ERROR album=$albumId $e');
      return null;
    }
  }

  /// Бесконечный «Мой поток»: сессия радио отдаёт свежие партии треков.
  /// В отличие от старого `/rotor/station/.../tracks`, сессия учитывает
  /// переданную очередь и не повторяет уже полученные треки.
  Future<YmWaveBatch> waveStart({
    int target = 20,
    int maxRounds = 2,
    Iterable<String> exclude = const [],
    bool Function(YmTrack track)? keep,
    List<String> seeds = const [],
  }) async {
    final seen = <String>{...exclude};
    final j = await _postJson('/rotor/session/new', {
      'seeds': [...seeds, 'user:onyourwave'],
      'queue': _queueTail(seen),
      'includeTracksInResponse': true,
      'includeWaveModel': false,
      'interactive': false,
    });
    final res = _resultMap(j);
    final sessionId = res['radioSessionId']?.toString();
    var batchId = res['batchId']?.toString();
    var terminated = res['terminated'] == true;
    final out = <YmTrack>[];
    _collectWave(res['sequence'], out, seen, keep);
    var rounds = 0;
    while (out.length < target &&
        sessionId != null &&
        !terminated &&
        rounds < maxRounds) {
      rounds++;
      YmWaveBatch more;
      try {
        more = await waveContinue(
          sessionId,
          queue: [...seen],
          target: target - out.length,
          maxRounds: 1,
          keep: keep,
        );
      } catch (e) {
        // Сеть может оборвать догрузку — отдаём то, что уже успели собрать.
        await diagLog('WAVE_CONTINUE_ERROR $e');
        break;
      }
      batchId = more.batchId ?? batchId;
      if (more.tracks.isEmpty) break;
      for (final t in more.tracks) {
        if (seen.add(t.trackId)) out.add(t);
      }
      terminated = more.terminated;
    }
    await diagLog('WAVE_START session=$sessionId tracks=${out.length}');
    return YmWaveBatch(
      sessionId: sessionId,
      batchId: batchId,
      tracks: out,
      terminated: terminated,
    );
  }

  /// Следующая партия треков уже запущенной сессии «Моего потока».
  Future<YmWaveBatch> waveContinue(
    String sessionId, {
    Iterable<String> queue = const [],
    int target = 10,
    int maxRounds = 2,
    bool Function(YmTrack track)? keep,
  }) async {
    final sent = <String>{...queue};
    final out = <YmTrack>[];
    String? batchId;
    var terminated = false;
    var unknown = false;
    var rounds = 0;
    while (out.length < target &&
        !terminated &&
        !unknown &&
        rounds < maxRounds) {
      rounds++;
      final j = await _postJson(
        '/rotor/session/${Uri.encodeComponent(sessionId)}/tracks',
        {'queue': _queueTail(sent)},
      );
      final res = _resultMap(j);
      batchId = res['batchId']?.toString() ?? batchId;
      terminated = res['terminated'] == true;
      unknown = res['unknownSession'] == true;
      // Если сервер не дал ни одного нового трека — дальше крутить раунды
      // бессмысленно. Отфильтрованные треки при этом считаются новыми:
      // следующая партия может подойти под фильтр.
      final raw = _collectWave(res['sequence'], out, sent, keep);
      if (raw == 0) break;
    }
    return YmWaveBatch(
      sessionId: sessionId,
      batchId: batchId,
      tracks: out,
      terminated: terminated || unknown,
    );
  }

  /// Обратная связь сессии: trackStarted / skip / like / dislike.
  Future<void> waveFeedback(
    String sessionId, {
    String? batchId,
    required String type,
    required YmTrack track,
    int seconds = 0,
  }) async {
    try {
      final event = <String, dynamic>{
        'type': type,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'trackId': track.trackId,
        if (type == 'skip' || type == 'trackFinished' || type == 'dislike')
          'totalPlayedSeconds': seconds,
      };
      await _postJson(
        '/rotor/session/${Uri.encodeComponent(sessionId)}/feedback',
        {
          'event': event,
          if (batchId != null && batchId.isNotEmpty) 'batchId': batchId,
        },
      );
    } catch (e) {
      await diagLog('WAVE_FEEDBACK_ERROR $type $e');
    }
  }

  Map<String, dynamic> _resultMap(dynamic j) {
    if (j is Map && j['result'] is Map) {
      return (j['result'] as Map).cast<String, dynamic>();
    }
    if (j is Map) return j.cast<String, dynamic>();
    return const {};
  }

  int _collectWave(
    dynamic sequence,
    List<YmTrack> out,
    Set<String> seen,
    bool Function(YmTrack track)? keep,
  ) {
    if (sequence is! List) return 0;
    var raw = 0;
    for (final e in sequence) {
      if (e is! Map) continue;
      final data = e['track'];
      if (data is! Map) continue;
      final track = trackFromJson(data.cast<String, dynamic>());
      if (track == null || track.id == 0) continue;
      if (!seen.add(track.trackId)) continue;
      raw++;
      if (keep != null && !keep(track)) continue;
      out.add(track);
    }
    return raw;
  }

  /// Треки «Моего потока» (превью + экран «Все»).
  Future<List<YmTrack>> waveTracks({int target = 24}) async {
    try {
      final batch = await waveStart(target: target);
      if (batch.tracks.isNotEmpty) return batch.tracks;
    } catch (e) {
      await diagLog('WAVE_SESSION_ERROR $e');
    }
    // Запасной вариант, если сессии недоступны.
    final j = await _get('/rotor/station/user:onyourwave/tracks', {
      'settings2': 'true',
    });
    final seq = (j['result']?['sequence'] ?? const []) as List;
    final out = <YmTrack>[];
    for (final e in seq) {
      if (e is Map && e['track'] is Map) {
        final tr = trackFromJson((e['track'] as Map).cast<String, dynamic>());
        if (tr != null && tr.id != 0) out.add(tr);
      }
    }
    return out;
  }

  /// Все треки исполнителя (постранично, без дублей).
  Future<List<YmTrack>> artistTracks(int artistId) async {
    final out = <YmTrack>[];
    final seen = <String>{};
    var page = 0;
    var total = 0;
    while (page < 30) {
      final j = await _get('/artists/$artistId/tracks', {
        'page': '$page',
        'page-size': '200',
      });
      final res = _resultMap(j);
      final list = (res['tracks'] ?? const []) as List;
      if (list.isEmpty) break;
      for (final item in list) {
        if (item is! Map) continue;
        final tr = trackFromJson(item.cast<String, dynamic>());
        if (tr != null && tr.id != 0 && seen.add(tr.trackId)) out.add(tr);
      }
      final pager = res['pager'];
      if (pager is Map) {
        total = int.tryParse('${pager['total'] ?? 0}') ?? total;
      }
      if (total > 0 && out.length >= total) break;
      if (list.length < 200) break;
      page++;
    }
    await diagLog('ARTIST_TRACKS artist=$artistId count=${out.length}');
    return out;
  }

  /// Создание плейлиста в коллекции пользователя.
  Future<YmPlaylist> createPlaylist(
    int uid,
    String title, {
    bool visibilityPublic = true,
  }) async {
    final j = await _post('/users/$uid/playlists/create', {
      'title': title,
      'visibility': visibilityPublic ? 'public' : 'private',
    });
    final p = _resultMap(j);
    final kind = int.tryParse('${p['kind'] ?? 0}') ?? 0;
    if (kind == 0) throw YmApiException(0, 'Плейлист не создан');
    final cover = p['cover'];
    final coverUri = cover is Map ? cover['uri']?.toString() : null;
    await diagLog('PLAYLIST_CREATED kind=$kind title=$title');
    return YmPlaylist(
      uid: uid,
      kind: kind,
      title: (p['title'] ?? title).toString(),
      trackCount: int.tryParse('${p['trackCount'] ?? 0}') ?? 0,
      coverUri: coverUri,
      visibilityPublic: visibilityPublic,
    );
  }

  /// Актуальные метаданные плейлиста — после переименования/смены доступа.
  Future<YmPlaylist> playlistByKind(int uid, int kind) async {
    final j = await _get('/users/$uid/playlists/$kind');
    final p = _resultMap(j);
    final cover = p['cover'];
    return YmPlaylist(
      uid: uid,
      kind: int.tryParse('${p['kind'] ?? kind}') ?? kind,
      title: (p['title'] ?? 'Плейлист').toString(),
      trackCount: int.tryParse('${p['trackCount'] ?? 0}') ?? 0,
      coverUri: cover is Map ? cover['uri']?.toString() : null,
      visibilityPublic: '${p['visibility'] ?? 'public'}' != 'private',
      description: (p['description'] ?? '').toString(),
    );
  }

  Future<void> renamePlaylist(int uid, int kind, String title) async {
    await _post('/users/$uid/playlists/$kind/name', {'value': title.trim()});
    await diagLog('PLAYLIST_RENAME kind=$kind');
  }

  Future<void> setPlaylistDescription(
    int uid,
    int kind,
    String description,
  ) async {
    await _post('/users/$uid/playlists/$kind/description', {
      'value': description.trim(),
    });
    await diagLog('PLAYLIST_DESCRIPTION kind=$kind');
  }

  Future<void> setPlaylistVisibility(
    int uid,
    int kind, {
    required bool visible,
  }) async {
    await _post('/users/$uid/playlists/$kind/visibility', {
      'value': visible ? 'public' : 'private',
    });
    await diagLog('PLAYLIST_VISIBILITY kind=$kind public=$visible');
  }

  Future<void> deletePlaylist(int uid, int kind) async {
    await _post('/users/$uid/playlists/$kind/delete', const {});
    await diagLog('PLAYLIST_DELETE kind=$kind');
  }

  /// Добавление трека в плейлист (через diff-операцию API).
  Future<void> addTrackToPlaylist(
    int uid,
    int kind,
    YmTrack track, {
    int? at,
  }) async {
    final meta = await _playlistMeta(uid, kind);
    final index = (at ?? meta.count).clamp(0, meta.count);
    await _changePlaylist(uid, kind, meta.revision, [_insertOp(index, track)]);
    await diagLog('PLAYLIST_ADD kind=$kind track=${track.trackId} at=$index');
  }

  /// Удаление трека из плейлиста по его позиции.
  Future<void> removeTrackFromPlaylist(int uid, int kind, int index) async {
    final meta = await _playlistMeta(uid, kind);
    if (index < 0 || index >= meta.count) return;
    await _changePlaylist(uid, kind, meta.revision, [
      {'op': 'delete', 'from': index, 'to': index + 1},
    ]);
    await diagLog('PLAYLIST_REMOVE kind=$kind index=$index');
  }

  /// Перемещение трека внутри плейлиста.
  ///
  /// API применяет несколько операций diff к исходному снимку, поэтому
  /// delete и insert отправляем двумя запросами: так порядок гарантирован.
  Future<void> moveTrackInPlaylist(
    int uid,
    int kind,
    int from,
    int to,
    YmTrack track,
  ) async {
    if (from == to) return;
    final meta = await _playlistMeta(uid, kind);
    if (from < 0 || from >= meta.count) return;
    final target = to.clamp(0, meta.count - 1);
    await _changePlaylist(uid, kind, meta.revision, [
      {'op': 'delete', 'from': from, 'to': from + 1},
    ]);
    try {
      final after = await _playlistMeta(uid, kind);
      await _changePlaylist(uid, kind, after.revision, [
        _insertOp(target, track),
      ]);
    } catch (e) {
      // Пытаемся вернуть трек на прежнее место, чтобы он не потерялся.
      try {
        final after = await _playlistMeta(uid, kind);
        await _changePlaylist(uid, kind, after.revision, [
          _insertOp(from, track),
        ]);
      } catch (_) {
        // Ничего не остаётся, кроме как сообщить об ошибке выше.
      }
      rethrow;
    }
    await diagLog('PLAYLIST_MOVE kind=$kind from=$from to=$target');
  }

  Map<String, dynamic> _insertOp(int at, YmTrack track) {
    return {
      'op': 'insert',
      'at': at,
      'tracks': [
        {
          'id': '${track.id}',
          if (track.albumId != null) 'albumId': '${track.albumId}',
        },
      ],
    };
  }

  Future<({int revision, int count})> _playlistMeta(int uid, int kind) async {
    final j = await _get('/users/$uid/playlists/$kind');
    final p = _resultMap(j);
    final revision = int.tryParse('${p['revision'] ?? 1}') ?? 1;
    final count =
        int.tryParse('${p['trackCount'] ?? 0}') ??
        (p['tracks'] is List ? (p['tracks'] as List).length : 0);
    return (revision: revision, count: count);
  }

  Future<void> _changePlaylist(
    int uid,
    int kind,
    int revision,
    List<Map<String, dynamic>> ops,
  ) async {
    await _post('/users/$uid/playlists/$kind/change', {
      'kind': '$kind',
      'revision': '$revision',
      'diff': jsonEncode(ops),
    });
  }

  /// Альбомы из «Мне нравится»: в отличие от треков, результат — сразу список.
  Future<List<YmAlbum>> likedAlbums(int uid) async {
    final j = await _get('/users/$uid/likes/albums');
    final list = (j['result'] ?? const []) as List;
    final out = <YmAlbum>[];
    for (final item in list) {
      if (item is! Map) continue;
      final album = albumFromJson(item.cast<String, dynamic>());
      if (album != null) out.add(album);
    }
    return out;
  }

  Future<List<YmArtist>> likedArtists(int uid) async {
    final j = await _get('/users/$uid/likes/artists');
    final list = (j['result'] ?? const []) as List;
    final out = <YmArtist>[];
    for (final item in list) {
      if (item is! Map) continue;
      final artist = artistFromJson(item.cast<String, dynamic>());
      if (artist != null) out.add(artist);
    }
    return out;
  }

  Future<List<YmTrack>> likedTracks(int uid) async {
    final j = await _get('/users/$uid/likes/tracks');
    final lib = (j['result']?['library'] ?? const {}) as Map<String, dynamic>;
    final list = (lib['tracks'] ?? const []) as List;
    final ids = <String>[];
    for (final e in list) {
      if (e is Map && e['id'] != null) {
        ids.add(
          e['albumId'] == null ? '${e['id']}' : '${e['id']}:${e['albumId']}',
        );
      }
    }
    return _tracksByIds(ids);
  }

  /// Полный поиск: исполнители, альбомы и треки одним запросом к `/search`.
  ///
  /// `type=all` — штатный режим Яндекса: в ответе сразу три группы с
  /// собственными `total`, поэтому можно показывать счётчики и грузить
  /// следующие страницы.
  Future<YmSearchResults> searchAll(String text, {int page = 0}) async {
    final j = await _get('/search', {
      'text': text,
      'type': 'all',
      'page': '$page',
    });
    final results = searchResultsFromJson((j as Map).cast<String, dynamic>());
    await diagLog(
      'SEARCH_API "$text" page=$page '
      'tracks=${results.tracks.length} artists=${results.artists.length} '
      'albums=${results.albums.length}',
    );
    return results;
  }

  /// Обратная совместимость: поиск только треков (плейлисты, похожие).
  Future<List<YmTrack>> searchTracks(String text) async {
    return (await searchAll(text)).tracks;
  }

  /// Все альбомы исполнителя; полный треклист каждого даёт albumTracks().
  Future<List<YmAlbum>> artistAlbums(int artistId, {int maxPages = 5}) async {
    final out = <YmAlbum>[];
    final seen = <int>{};
    const pageSize = 100;
    for (var page = 0; page < maxPages; page++) {
      final j = await _get('/artists/$artistId/direct-albums', {
        'page': '$page',
        'page-size': '$pageSize',
        'sort-by': 'year',
      });
      final res = _resultMap(j);
      final list = res['albums'] ?? res['results'];
      if (list is! List || list.isEmpty) break;
      for (final item in list) {
        if (item is! Map) continue;
        final album = albumFromJson(item.cast<String, dynamic>());
        if (album != null && seen.add(album.id)) out.add(album);
      }
      final pager = res['pager'];
      final total =
          pager is Map ? int.tryParse('${pager['total'] ?? 0}') ?? 0 : 0;
      if (total > 0 && out.length >= total) break;
      if (list.length < pageSize) break;
    }
    await diagLog('ARTIST_ALBUMS artist=$artistId count=${out.length}');
    return out;
  }

  /// Похожие треки по мотивам текущего: сначала пробуем родную подборку
  /// Яндекса, при её отсутствии — поиск по исполнителю.
  Future<List<YmTrack>> similarTracks(YmTrack track) async {
    final out = <YmTrack>[];
    final seen = <String>{track.trackId};
    try {
      final j = await _get('/tracks/${track.id}/similar');
      final res = _resultMap(j);
      final list = (res['similarTracks'] ?? res['tracks'] ?? const []) as List;
      for (final item in list) {
        if (item is! Map) continue;
        final tr = trackFromJson(item.cast<String, dynamic>());
        if (tr == null || tr.id == 0) continue;
        if (seen.add(tr.trackId)) out.add(tr);
      }
    } catch (e) {
      await diagLog('SIMILAR_ERROR track=${track.trackId} $e');
    }
    if (out.isNotEmpty) {
      await diagLog('SIMILAR track=${track.trackId} count=${out.length}');
      return out;
    }
    // Резерв: та же атмосфера у исполнителя, если сервер не дал подборку.
    try {
      final searched = await searchTracks(track.artists);
      for (final tr in searched) {
        if (tr.id != 0 && seen.add(tr.trackId)) out.add(tr);
        if (out.length >= 30) break;
      }
      await diagLog(
        'SIMILAR_FALLBACK track=${track.trackId} count=${out.length}',
      );
    } catch (e) {
      await diagLog('SIMILAR_FALLBACK_ERROR track=${track.trackId} $e');
    }
    return out;
  }

  Future<List<YmTrack>> _tracksByIds(List<String> ids) async {
    final out = <YmTrack>[];
    for (var i = 0; i < ids.length; i += 100) {
      final end = i + 100 > ids.length ? ids.length : i + 100;
      final chunk = ids.sublist(i, end);
      final j = await _get('/tracks', {'track-ids': chunk.join(',')});
      for (final t in (j['result'] ?? const []) as List) {
        if (t is Map) {
          final tr = trackFromJson(t.cast<String, dynamic>());
          if (tr != null) out.add(tr);
        }
      }
    }
    return out;
  }

  Future<List<YmTrack>> playlistTracks(YmPlaylist p) async {
    dynamic j;
    try {
      // Свои плейлисты надёжнее отдаёт пользовательский endpoint.
      j = await _get('/users/${p.uid}/playlists/${p.kind}');
    } catch (_) {
      j = await _get('/playlists/${p.uid}:${p.kind}');
    }
    final list = (j['result']?['tracks'] ?? const []) as List;
    final out = <YmTrack>[];
    for (final item in list) {
      if (item is! Map) continue;
      final t = trackFromJson(item.cast<String, dynamic>());
      if (t != null && t.id != 0) out.add(t);
    }
    return out;
  }

  /// Возвращает прямую ссылку на mp3-поток (320 kbps, иначе лучший доступный).
  Future<String> streamUrl(YmTrack track) async {
    final sw = Stopwatch()..start();
    final j = await _get('/tracks/${track.trackId}/download-info');
    final list = (j['result'] ?? const []) as List;
    if (list.isEmpty) throw YmApiException(0, 'Нет вариантов загрузки');
    Map<String, dynamic>? best;
    for (final item in list) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      if (m['codec'] != 'mp3') continue;
      final br = int.tryParse('${m['bitrateInKbps'] ?? 0}') ?? 0;
      if (best == null ||
          br > (int.tryParse('${best['bitrateInKbps'] ?? 0}') ?? 0)) {
        best = m;
      }
    }
    best ??= (list.first as Map).cast<String, dynamic>();
    final infoUrl = best['downloadInfoUrl']?.toString();
    if (infoUrl == null) throw YmApiException(0, 'Нет downloadInfoUrl');

    final xmlResp = await _client
        .get(Uri.parse(infoUrl), headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (xmlResp.statusCode != 200) {
      throw YmApiException(xmlResp.statusCode, 'XML ${xmlResp.statusCode}');
    }
    final xml = xmlResp.body;
    String? tag(String name) {
      final m = RegExp('<$name>([^<]+)</$name>').firstMatch(xml);
      return m?.group(1);
    }

    final host = tag('host');
    final path = tag('path');
    final ts = tag('ts');
    final s = tag('s');
    if (host == null ||
        path == null ||
        ts == null ||
        s == null ||
        path.isEmpty) {
      throw YmApiException(0, 'Некорректный XML');
    }
    final sign = md5
        .convert(utf8.encode('$_salt${path.substring(1)}$s'))
        .toString();
    final url = 'https://$host/get-mp3/$sign/$ts$path';
    // Не ждём запись в файл: лог не должен задерживать старт трека.
    unawaited(
      diagLog(
        'STREAM track=${track.trackId} codec=${best['codec']} '
        'br=${best['bitrateInKbps']} ms=${sw.elapsedMilliseconds}',
      ),
    );
    return url;
  }
}
