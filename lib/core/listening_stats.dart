import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'diag.dart';
import 'genres.dart';
import 'models.dart';

/// Одно прослушивание: трек, когда включили и сколько реально послушали.
class ListenEvent {
  ListenEvent({
    required this.trackId,
    required this.title,
    required this.artists,
    required this.startedAt,
    this.albumId,
    this.coverUri,
    this.genre,
    this.durationMs = 0,
    this.seconds = 0,
    this.completed = false,
  });

  final String trackId;
  final String title;
  final String artists;
  final int? albumId;
  final String? coverUri;
  final int durationMs;
  final DateTime startedAt;

  /// Жанр альбома (`electronics`, `rusrap`). Может уточниться после старта.
  String? genre;

  /// Сколько секунд трек реально звучал.
  int seconds;

  /// Дошёл ли трек до конца.
  bool completed;

  Map<String, dynamic> toJson() => {
    'id': trackId,
    'title': title,
    'artists': artists,
    if (albumId != null) 'album': albumId,
    if (coverUri != null) 'cover': coverUri,
    if (genre != null) 'genre': genre,
    'duration': durationMs,
    'start': startedAt.millisecondsSinceEpoch,
    'seconds': seconds,
    if (completed) 'completed': true,
  };

  static ListenEvent? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString();
    final start = int.tryParse('${raw['start'] ?? 0}') ?? 0;
    if (id == null || id.isEmpty || start <= 0) return null;
    return ListenEvent(
      trackId: id,
      title: (raw['title'] ?? 'Без названия').toString(),
      artists: (raw['artists'] ?? 'Неизвестный исполнитель').toString(),
      albumId: int.tryParse('${raw['album'] ?? ''}'),
      coverUri: raw['cover']?.toString(),
      genre: raw['genre']?.toString(),
      durationMs: int.tryParse('${raw['duration'] ?? 0}') ?? 0,
      startedAt: DateTime.fromMillisecondsSinceEpoch(start),
      seconds: int.tryParse('${raw['seconds'] ?? 0}') ?? 0,
      completed: raw['completed'] == true,
    );
  }

  YmTrack toTrack() => YmTrack(
    id: int.tryParse(trackId.split(':').first) ?? 0,
    albumId: albumId,
    title: title,
    artists: artists,
    durationMs: durationMs,
    coverUri: coverUri,
    genre: genre,
  );
}

/// Текущее прослушивание: даёт треку «дожить» до переключения трека.
class PlaySession {
  PlaySession._(this._stats, this.event);

  final ListeningStats _stats;
  final ListenEvent event;
  bool _closed = false;

  /// Отмечает, что трек доиграл до конца (время засчитается при `finish`).
  void markCompleted() {
    if (_closed || event.completed) return;
    event.completed = true;
    _stats._commit();
  }

  /// Уточняет жанр, когда он подгрузился после старта трека.
  void setGenre(String? genre) {
    if (_closed || genre == null || genre.isEmpty) return;
    if (event.genre == genre) return;
    event.genre = genre;
    _stats._commit();
  }

  /// Завершает прослушивание. [seconds] — позиция плеера на момент ухода.
  void finish({required int seconds, bool completed = false}) {
    if (_closed) return;
    _closed = true;
    var value = seconds < 0 ? 0 : seconds;
    if (event.durationMs > 0) {
      value = value.clamp(0, (event.durationMs / 1000).ceil());
    }
    event.seconds = value;
    if (completed) event.completed = true;
    _stats._commit();
  }
}

/// Сводка прослушиваний за период.
class GenreStat {
  const GenreStat({
    required this.label,
    required this.seconds,
    required this.plays,
    required this.weight,
  });

  final String label;
  final int seconds;
  final int plays;
  final int weight;

  Duration get time => Duration(seconds: seconds);
}

class ArtistStat {
  const ArtistStat({
    required this.name,
    required this.seconds,
    required this.plays,
    required this.weight,
  });

  final String name;
  final int seconds;
  final int plays;
  final int weight;

  Duration get time => Duration(seconds: seconds);
}

class TrackStat {
  const TrackStat({
    required this.event,
    required this.seconds,
    required this.plays,
    required this.weight,
  });

  final ListenEvent event;
  final int seconds;
  final int plays;
  final int weight;

  Duration get time => Duration(seconds: seconds);
}

class ListeningSummary {
  const ListeningSummary({
    required this.plays,
    required this.totalSeconds,
    required this.totalWeight,
    required this.uniqueTracks,
    required this.uniqueArtists,
    required this.genres,
    required this.artists,
    required this.tracks,
    required this.byHour,
  });

  final int plays;
  final int totalSeconds;
  final int totalWeight;
  final int uniqueTracks;
  final int uniqueArtists;
  final List<GenreStat> genres;
  final List<ArtistStat> artists;
  final List<TrackStat> tracks;

  /// Прослушанные секунды по часам суток: индекс 0–23.
  final List<int> byHour;

  bool get isEmpty => plays == 0;
  Duration get totalTime => Duration(seconds: totalSeconds);
  GenreStat? get topGenre => genres.isEmpty ? null : genres.first;
  ArtistStat? get topArtist => artists.isEmpty ? null : artists.first;

  /// Доля жанра/исполнителя в общем времени с учётом «нулевых» стартов.
  double share(int weight) =>
      totalWeight <= 0 ? 0 : (weight / totalWeight).clamp(0.0, 1.0);
}

/// Локальная статистика прослушиваний.
///
/// Файл `ymusic/listening_stats.json` не покидает устройство. События
/// накапливаются при каждом старте трека; при переключении сохраняется
/// позиция, поэтому в статистику попадает реально прослушанное время,
/// а не полная длительность пропущенных треков.
class ListeningStats extends ChangeNotifier {
  /// Сколько событий храним (примерно несколько месяцев активного слушания).
  static const int maxEvents = 5000;

  /// Старше этого срока события удаляются.
  static const int maxAgeDays = 365;

  final List<ListenEvent> _events;
  final File? _fileOverride;
  Future<void>? _loading;
  Future<void> _tail = Future<void>.value();
  Timer? _saveTimer;
  bool _disposed = false;

  /// [file] подменяет путь к файлу, [events] наполняет статистику — это
  /// нужно тестам, чтобы проверить агрегацию и сохранение без path_provider.
  ListeningStats({File? file, Iterable<ListenEvent>? events})
    : _fileOverride = file,
      _events = [...?events];

  List<ListenEvent> get events => List<ListenEvent>.unmodifiable(_events);

  int get trackCount => _events.length;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<File> _file() async {
    final override = _fileOverride;
    if (override != null) {
      final folder = override.parent;
      if (!await folder.exists()) await folder.create(recursive: true);
      return override;
    }
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/ymusic');
    if (!await folder.exists()) await folder.create(recursive: true);
    return File('${folder.path}/listening_stats.json');
  }

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final raw = jsonDecode(await file.readAsString());
      final list = raw is Map ? raw['events'] : raw;
      if (list is! List) return;
      final loaded = <ListenEvent>[];
      for (final entry in list) {
        final event = ListenEvent.fromJson(entry);
        if (event != null) loaded.add(event);
      }
      // Новые события могли появиться до окончания чтения файла — они
      // должны остаться в конце списка.
      _events.insertAll(0, loaded);
      _trim();
      await diagLog('LISTEN_STATS loaded=${_events.length}');
    } catch (e) {
      await diagLog('LISTEN_STATS_LOAD_ERROR $e');
    }
  }

  /// Начинает новое прослушивание и сразу сохраняет факт запуска.
  PlaySession begin(YmTrack track) {
    final event = ListenEvent(
      trackId: track.trackId,
      title: track.title,
      artists: track.artists,
      albumId: track.albumId,
      coverUri: track.coverUri,
      genre: track.genre,
      durationMs: track.durationMs,
      startedAt: DateTime.now(),
    );
    _events.add(event);
    _trim();
    _scheduleSave();
    notifyListeners();
    return PlaySession._(this, event);
  }

  void _commit() {
    _scheduleSave();
    notifyListeners();
  }

  void _trim() {
    final cutoff = DateTime.now().subtract(const Duration(days: maxAgeDays));
    _events.removeWhere((event) => event.startedAt.isBefore(cutoff));
    if (_events.length > maxEvents) {
      _events.removeRange(0, _events.length - maxEvents);
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_save());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _save();
  }

  Future<void> _save() {
    return _tail = _tail.then((_) async {
      await ensureLoaded();
      final snapshot = _events.map((event) => event.toJson()).toList();
      try {
        final file = await _file();
        await file.writeAsString(
          jsonEncode({'version': 1, 'events': snapshot}),
          flush: true,
        );
      } catch (e) {
        await diagLog('LISTEN_STATS_SAVE_ERROR $e');
      }
    });
  }

  /// Сводка за [window]. `null` — всё время.
  ListeningSummary summary({Duration? window}) {
    final now = DateTime.now();
    final from = window == null ? null : now.subtract(window);
    final genreAgg = <String, _Agg>{};
    final artistAgg = <String, _Agg>{};
    final trackAgg = <String, _Agg>{};
    final byHour = List<int>.filled(24, 0);
    var plays = 0;
    var seconds = 0;
    var weight = 0;

    for (final event in _events) {
      if (from != null && event.startedAt.isBefore(from)) continue;
      plays++;
      seconds += event.seconds;
      // Нулевые прослушивания (только начали трек) всё равно учитываем,
      // иначе свежие данные выглядели бы пустыми.
      final w = event.seconds > 0 ? event.seconds : 1;
      weight += w;
      byHour[event.startedAt.hour] += w;

      final genreKey = (event.genre == null || event.genre!.isEmpty)
          ? 'other'
          : event.genre!;
      genreAgg.putIfAbsent(genreKey, _Agg.new).add(w, event.seconds);
      artistAgg.putIfAbsent(event.artists, _Agg.new).add(w, event.seconds);
      trackAgg
          .putIfAbsent(event.trackId, _Agg.new)
          .add(w, event.seconds, event);
    }

    final genres =
        genreAgg.entries
            .map(
              (entry) => GenreStat(
                label: Genres.label(entry.key),
                seconds: entry.value.seconds,
                plays: entry.value.plays,
                weight: entry.value.weight,
              ),
            )
            .toList()
          ..sort((a, b) => b.weight.compareTo(a.weight));

    final artists =
        artistAgg.entries
            .map(
              (entry) => ArtistStat(
                name: entry.key,
                seconds: entry.value.seconds,
                plays: entry.value.plays,
                weight: entry.value.weight,
              ),
            )
            .toList()
          ..sort((a, b) => b.weight.compareTo(a.weight));

    final tracks =
        trackAgg.entries
            .map(
              (entry) => TrackStat(
                event: entry.value.event!,
                seconds: entry.value.seconds,
                plays: entry.value.plays,
                weight: entry.value.weight,
              ),
            )
            .toList()
          ..sort((a, b) => b.weight.compareTo(a.weight));

    return ListeningSummary(
      plays: plays,
      totalSeconds: seconds,
      totalWeight: weight,
      uniqueTracks: trackAgg.length,
      uniqueArtists: artistAgg.length,
      genres: genres,
      artists: artists,
      tracks: tracks,
      byHour: byHour,
    );
  }

  Future<void> clear() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _events.clear();
    notifyListeners();
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (e) {
      await diagLog('LISTEN_STATS_CLEAR_ERROR $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    if (_events.isNotEmpty) unawaited(_save());
    super.dispose();
  }

  /// Публичный признак нужен тестам и защите от записи после dispose.
  bool get isDisposed => _disposed;
}

class _Agg {
  int seconds = 0;
  int plays = 0;
  int weight = 0;
  ListenEvent? event;

  void add(int w, int sec, [ListenEvent? source]) {
    weight += w;
    seconds += sec;
    plays++;
    if (source != null) event = source;
  }
}
