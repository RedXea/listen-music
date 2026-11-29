class YmAccount {
  final String login;
  final int uid;
  final String displayName;

  const YmAccount({
    required this.login,
    required this.uid,
    required this.displayName,
  });

  /// Имя для интерфейса: если в профиле только телефон (без букв),
  /// показываем логин — так приветствие читается как имя, а не как номер.
  String get name {
    final value = displayName.trim();
    return RegExp(r'\p{L}', unicode: true).hasMatch(value) ? value : login;
  }
}

class YmPlaylist {
  final int uid;
  final int kind;
  final String title;
  final int trackCount;
  final String? coverUri;

  /// Публичный плейлист виден другим слушателям, приватный — только вам.
  final bool visibilityPublic;
  final String description;

  const YmPlaylist({
    required this.uid,
    required this.kind,
    required this.title,
    required this.trackCount,
    this.coverUri,
    this.visibilityPublic = true,
    this.description = '',
  });

  static const Object _unchanged = Object();

  YmPlaylist copyWith({
    String? title,
    int? trackCount,
    Object? coverUri = _unchanged,
    bool? visibilityPublic,
    String? description,
  }) {
    return YmPlaylist(
      uid: uid,
      kind: kind,
      title: title ?? this.title,
      trackCount: trackCount ?? this.trackCount,
      coverUri: identical(coverUri, _unchanged)
          ? this.coverUri
          : coverUri as String?,
      visibilityPublic: visibilityPublic ?? this.visibilityPublic,
      description: description ?? this.description,
    );
  }
}

class YmArtist {
  final int id;
  final String name;

  /// Аватар из поиска/подборок (`cover.uri` с `%%` под размер).
  final String? coverUri;

  /// Количество альбомов и треков, которое прислал Яндекс в `counts`.
  final int albumCount;
  final int trackCount;

  const YmArtist({
    required this.id,
    required this.name,
    this.coverUri,
    this.albumCount = 0,
    this.trackCount = 0,
  });

  String coverUrl([String size = '400x400']) {
    final c = coverUri;
    if (c == null || c.isEmpty) return '';
    final host = c.startsWith('http') ? '' : 'https://';
    return '$host${c.replaceAll('%%', size)}';
  }
}

/// Альбом или сингл из лендинга Яндекс Музыки.
class YmAlbum {
  final int id;
  final String title;
  final String artists;
  final String? coverUri;
  final int year;
  final int trackCount;
  final String? genre;

  const YmAlbum({
    required this.id,
    required this.title,
    required this.artists,
    this.coverUri,
    this.year = 0,
    this.trackCount = 0,
    this.genre,
  });

  String coverUrl([String size = '400x400']) {
    final c = coverUri;
    if (c == null || c.isEmpty) return '';
    final host = c.startsWith('http') ? '' : 'https://';
    return '$host${c.replaceAll('%%', size)}';
  }
}

/// Полка главной из `/landing3`: новинки, чарт и популярные плейлисты.
class YmHomeShelves {
  const YmHomeShelves({
    this.newReleases = const [],
    this.chart = const [],
    this.popularPlaylists = const [],
  });

  final List<YmAlbum> newReleases;
  final List<YmTrack> chart;
  final List<YmPlaylist> popularPlaylists;

  bool get isEmpty =>
      newReleases.isEmpty && chart.isEmpty && popularPlaylists.isEmpty;
}

/// Полный набор результатов поиска: исполнители, альбомы и треки сразу.
class YmSearchResults {
  const YmSearchResults({
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.tracksTotal = 0,
    this.artistsTotal = 0,
    this.albumsTotal = 0,
  });

  final List<YmTrack> tracks;
  final List<YmArtist> artists;
  final List<YmAlbum> albums;

  /// `total` от Яндекса — нужен, чтобы показать «Показать ещё».
  final int tracksTotal;
  final int artistsTotal;
  final int albumsTotal;

  bool get isEmpty => tracks.isEmpty && artists.isEmpty && albums.isEmpty;

  /// Добавляет следующую страницу без повторов (поиск часто возвращает
  /// одни и те же треки в разных разделах).
  YmSearchResults merge(YmSearchResults other) {
    final trackIds = tracks.map((t) => t.trackId).toSet();
    final artistIds = artists.map((a) => a.id).toSet();
    final albumIds = albums.map((a) => a.id).toSet();

    final moreTracks = <YmTrack>[];
    for (final t in other.tracks) {
      if (trackIds.add(t.trackId)) moreTracks.add(t);
    }
    final moreArtists = <YmArtist>[];
    for (final a in other.artists) {
      if (artistIds.add(a.id)) moreArtists.add(a);
    }
    final moreAlbums = <YmAlbum>[];
    for (final a in other.albums) {
      if (albumIds.add(a.id)) moreAlbums.add(a);
    }

    return YmSearchResults(
      tracks: <YmTrack>[...tracks, ...moreTracks],
      artists: <YmArtist>[...artists, ...moreArtists],
      albums: <YmAlbum>[...albums, ...moreAlbums],
      tracksTotal: other.tracksTotal > 0 ? other.tracksTotal : tracksTotal,
      artistsTotal: other.artistsTotal > 0 ? other.artistsTotal : artistsTotal,
      albumsTotal: other.albumsTotal > 0 ? other.albumsTotal : albumsTotal,
    );
  }
}

/// Партия треков сессии «Моего потока».
class YmWaveBatch {
  final String? sessionId;
  final String? batchId;
  final List<YmTrack> tracks;
  final bool terminated;

  const YmWaveBatch({
    required this.tracks,
    this.sessionId,
    this.batchId,
    this.terminated = false,
  });
}

class YmTrack {
  final int id;
  final int? albumId;
  final String title;
  final String artists;
  final int durationMs;
  final String? coverUri;
  final String? genre;
  final List<YmArtist> artistsInfo;

  const YmTrack({
    required this.id,
    required this.albumId,
    required this.title,
    required this.artists,
    required this.durationMs,
    this.coverUri,
    this.genre,
    this.artistsInfo = const [],
  });

  String get trackId => albumId == null ? '$id' : '$id:$albumId';
  Duration get duration => Duration(milliseconds: durationMs);
  YmArtist? get primaryArtist => artistsInfo.isEmpty ? null : artistsInfo.first;

  String coverUrl([String size = '400x400']) {
    final c = coverUri;
    if (c == null || c.isEmpty) return '';
    final host = c.startsWith('http') ? '' : 'https://';
    return '$host${c.replaceAll('%%', size)}';
  }
}

String? _str(dynamic v) => v is String && v.isNotEmpty ? v : null;

String _artists(dynamic list) {
  if (list is! List) return '';
  return list
      .map((a) => a is Map ? (a['name'] ?? '') : '')
      .where((s) => s.toString().isNotEmpty)
      .join(', ');
}

List<YmArtist> _artistList(dynamic list) {
  if (list is! List) return const [];
  final out = <YmArtist>[];
  for (final a in list) {
    if (a is! Map) continue;
    final artist = artistFromJson(a.cast<String, dynamic>());
    if (artist != null) out.add(artist);
  }
  return out;
}

/// Исполнитель из поиска: у него есть аватар и счётчики альбомов/треков.
YmArtist? artistFromJson(Map<String, dynamic> j) {
  final id = int.tryParse('${j['id'] ?? 0}') ?? 0;
  final name = _str(j['name']);
  if (id == 0 || name == null) return null;
  final cover = j['cover'];
  String? coverUri;
  if (cover is Map) {
    coverUri = _str(cover['uri']) ?? _str(cover['ogImage']);
  }
  coverUri ??= _str(j['ogImage']);
  final counts = j['counts'];
  int count(String key) =>
      counts is Map ? int.tryParse('${counts[key] ?? 0}') ?? 0 : 0;
  return YmArtist(
    id: id,
    name: name,
    coverUri: coverUri,
    albumCount: count('directAlbums'),
    trackCount: count('tracks'),
  );
}

YmAlbum? albumFromJson(Map<String, dynamic> j) {
  final id = int.tryParse('${j['id'] ?? 0}') ?? 0;
  if (id == 0) return null;
  final artists = _artists(j['artists']);
  return YmAlbum(
    id: id,
    title: _str(j['title']) ?? 'Без названия',
    artists: artists.isEmpty ? 'Неизвестный исполнитель' : artists,
    coverUri: _str(j['coverUri']) ?? _str(j['ogImage']),
    year: int.tryParse('${j['year'] ?? 0}') ?? 0,
    trackCount: int.tryParse('${j['trackCount'] ?? 0}') ?? 0,
    genre: _str(j['genre']),
  );
}

YmTrack? trackFromJson(Map<String, dynamic> j) {
  final raw = j['track'] is Map<String, dynamic>
      ? j['track'] as Map<String, dynamic>
      : j;
  final id = raw['id'];
  if (id == null) return null;
  final albums = raw['albums'];
  int? albumId;
  if (raw['albumId'] != null) {
    albumId = int.tryParse('${raw['albumId']}');
  } else if (albums is List && albums.isNotEmpty && albums.first is Map) {
    albumId = int.tryParse('${(albums.first as Map)['id']}');
  }
  final albumGenre = albums is List && albums.isNotEmpty && albums.first is Map
      ? _str((albums.first as Map)['genre'])
      : null;
  return YmTrack(
    id: int.tryParse('$id') ?? 0,
    albumId: albumId,
    title: _str(raw['title']) ?? 'Без названия',
    artists: _artists(raw['artists']).ifEmpty('Неизвестный исполнитель'),
    durationMs: int.tryParse('${raw['durationMs'] ?? 0}') ?? 0,
    coverUri:
        _str(raw['coverUri']) ??
        (albums is List && albums.isNotEmpty && albums.first is Map
            ? _str((albums.first as Map)['coverUri'])
            : null),
    genre: _str(raw['genre']) ?? albumGenre,
    artistsInfo: _artistList(raw['artists']),
  );
}

List<dynamic> _searchItems(dynamic group) =>
    group is Map && group['results'] is List
        ? group['results'] as List
        : const [];

int _searchTotal(dynamic group) => group is Map
    ? int.tryParse('${group['total'] ?? 0}') ?? 0
    : 0;

/// Разбирает ответ `/search?type=all`: три группы сразу.
YmSearchResults searchResultsFromJson(Map<String, dynamic> root) {
  final result = root['result'] is Map
      ? (root['result'] as Map).cast<String, dynamic>()
      : root;

  final tracks = <YmTrack>[];
  for (final e in _searchItems(result['tracks'])) {
    if (e is! Map) continue;
    final track = trackFromJson(e.cast<String, dynamic>());
    if (track != null && track.id != 0) tracks.add(track);
  }
  final artists = <YmArtist>[];
  for (final e in _searchItems(result['artists'])) {
    if (e is! Map) continue;
    final artist = artistFromJson(e.cast<String, dynamic>());
    if (artist != null) artists.add(artist);
  }
  final albums = <YmAlbum>[];
  for (final e in _searchItems(result['albums'])) {
    if (e is! Map) continue;
    final album = albumFromJson(e.cast<String, dynamic>());
    if (album != null) albums.add(album);
  }

  return YmSearchResults(
    tracks: tracks,
    artists: artists,
    albums: albums,
    tracksTotal: _searchTotal(result['tracks']),
    artistsTotal: _searchTotal(result['artists']),
    albumsTotal: _searchTotal(result['albums']),
  );
}

extension _EmptyStr on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
