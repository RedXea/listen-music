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

  const YmPlaylist({
    required this.uid,
    required this.kind,
    required this.title,
    required this.trackCount,
    this.coverUri,
  });
}

class YmArtist {
  final int id;
  final String name;

  const YmArtist({required this.id, required this.name});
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
    final id = int.tryParse('${a['id'] ?? 0}') ?? 0;
    final name = _str(a['name']);
    if (id != 0 && name != null) {
      out.add(YmArtist(id: id, name: name));
    }
  }
  return out;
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

extension _EmptyStr on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
