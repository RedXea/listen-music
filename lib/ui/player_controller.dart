import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../core/app_settings.dart';
import '../core/diag.dart';
import '../core/discord_presence.dart';
import '../core/listening_stats.dart';
import '../core/models.dart';
import '../core/player_style.dart';
import '../core/system_volume.dart';
import '../core/wave_feedback.dart';
import '../core/wave_filters.dart';
import '../core/wave_history.dart';
import '../core/wave_mixer.dart';
import '../core/ym_api.dart';

enum PlayerRepeatMode { off, all, one }

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.api, {
    this.uid = 0,
    this.login = '',
    WaveHistory? history,
    ListeningStats? listeningStats,
    AndroidEqualizer? equalizer,
    AndroidLoudnessEnhancer? loudnessEnhancer,
  }) : equalizer = equalizer,
       loudnessEnhancer = loudnessEnhancer,
       history = history ?? WaveHistory(),
       stats = listeningStats ?? ListeningStats(),
       _systemVolume = SystemVolume.instance,
       _player = AudioPlayer(
         audioPipeline: AudioPipeline(
           androidAudioEffects: [?equalizer, ?loudnessEnhancer],
         ),
       ) {
    _settingsReady = _restoreSettings();
    unawaited(_settingsReady);
    unawaited(stats.ensureLoaded());
    _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        final elapsed = DateTime.now().difference(_startedAt).inMilliseconds;
        final dur = _player.duration ?? current?.duration;
        final pos = _player.position > _lastPos ? _player.position : _lastPos;
        final nearEnd =
            dur != null &&
            dur.inMilliseconds > 0 &&
            pos.inMilliseconds >= dur.inMilliseconds - 5000;
        _statsSession?.markCompleted();
        diagLog(
          'PLAYER_COMPLETED elapsed=$elapsed switching=$_switching loading=$loading '
          'pos=$pos lastPos=$_lastPos duration=$dur nearEnd=$nearEnd '
          'index=$index queue=${queue.length}',
        );
        // Защита от ложных «completed»: событие засчитывается только если
        // позиция действительно дошла до конца трека.
        if (!_switching &&
            !_autoAdvancing &&
            !loading &&
            elapsed > 1000 &&
            nearEnd) {
          if (_sleepAtTrackEnd) {
            _sleepAtTrackEnd = false;
            _sleepChoice = null;
            unawaited(_player.pause());
            notifyListeners();
            return;
          }
          // just_audio may emit «completed» twice in a row; без этого флага
          // второй next() успевал перескочить через трек, пока первый ждал
          // записи в лог.
          _autoAdvancing = true;
          next(auto: true).whenComplete(() => _autoAdvancing = false);
        }
      }
      notifyListeners();
    });
    _player.positionStream.listen((p) {
      _lastPos = p;
    });
    // На Android громкость общая с системой — значение приходит из
    // SystemVolume. На остальных платформах регулируем сам плеер.
    if (!_systemVolume.available) {
      _player.volumeStream.listen((v) {
        volume = v;
        _rememberAudible(v);
        notifyListeners();
      });
    } else {
      _volumeSub = _systemVolume.changes.listen(_onSystemVolume);
      unawaited(_initSystemVolume());
    }
    _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        diagLog('PLAYBACK_STREAM_ERROR $e');
      },
    );
  }

  final YmApi api;
  final int uid;
  final String login;
  final AndroidEqualizer? equalizer;
  final AndroidLoudnessEnhancer? loudnessEnhancer;

  /// История прослушанного: новые сессии потока исключают эти треки.
  final WaveHistory history;

  /// Сборщик «Моего потока»: Rotor + похожие треки + новинки.
  late final WaveMixer waveMixer = WaveMixer(api: api, history: history);

  /// Статистика прослушиваний для личного кабинета.
  final ListeningStats stats;

  final AudioPlayer _player;
  final SystemVolume _systemVolume;
  StreamSubscription<double>? _volumeSub;
  double _lastAudible = 1.0;
  bool _disposed = false;

  List<YmTrack> queue = [];
  int index = 0;
  bool loading = false;
  bool waveMode = false;
  bool shuffle = false;
  PlayerRepeatMode repeatMode = PlayerRepeatMode.off;
  double volume = 1.0;
  String? error;
  final Set<String> likedIds = <String>{};
  final Set<int> likedAlbumIds = <int>{};
  final Set<int> likedArtistIds = <int>{};
  List<YmTrack>? _preShuffle;
  String? _waveSessionId;
  String? _waveBatchId;
  final Set<String> _waveSeen = <String>{};

  /// Какие треки играть в «Моём потоке». Меняется из листа «Настроить».
  WaveFilters waveFilters = const WaveFilters();

  /// Оформление полноэкранного плеера: обложка, фон, акцент.
  PlayerStyle playerStyle = PlayerStyle.defaults;

  /// Показывать трек в статусе Discord (только Windows).
  bool discordEnabled = false;

  /// Application ID из Discord Developer Portal.
  String discordAppId = '';

  /// Растёт при смене фильтров — главная перезагружает превью потока.
  int waveFiltersRevision = 0;

  AppSettings? _settings;
  late final Future<void> _settingsReady;

  Timer? _sleepTimer;
  DateTime? _sleepAt;
  Duration? _sleepChoice;
  bool _sleepAtTrackEnd = false;

  /// Растёт при изменении коллекции (лайки, плейлисты) — экраны обновляются.
  int libraryRevision = 0;

  int _loadToken = 0;
  bool _switching = false;
  bool _autoAdvancing = false;

  /// Сколько треков подряд не удалось запустить: защита от бесконечного
  /// перескакивания, если, например, пропал интернет.
  int _loadErrorStreak = 0;
  bool _waveFetching = false;
  DateTime _startedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _lastPos = Duration.zero;
  PlaySession? _statsSession;

  /// Трек, для которого уже отправлен `trackStarted`. По нему же уходит
  /// `skip`/`trackFinished`, когда пользователь уходит с трека.
  String? _feedbackTrackId;
  bool _feedbackDone = false;

  /// Сессия последнего превью потока с главной: если пользователь запускает
  /// поток из превью, продолжаем именно её, чтобы работала обратная связь.
  String? _previewSessionId;
  String? _previewBatchId;

  /// Готовые ссылки на поток: download-info + XML стоят двух запросов,
  /// поэтому соседние треки подогреваются заранее.
  final Map<String, _CachedStream> _streamCache = <String, _CachedStream>{};
  final Map<String, Future<String>> _streamPending = <String, Future<String>>{};
  static const Duration _streamTtl = Duration(minutes: 12);
  static const int _streamCacheLimit = 40;

  AudioPlayer get player => _player;
  YmTrack? get current => queue.isEmpty ? null : queue[index];
  bool get playing => _player.playing;

  bool isLiked(YmTrack track) => likedIds.contains(track.trackId);

  bool isAlbumLiked(int id) => likedAlbumIds.contains(id);

  bool isArtistLiked(int id) => likedArtistIds.contains(id);

  /// Обложка плейлиста, выбранная в приложении (см. AppSettings).
  String? playlistCover(YmPlaylist playlist) =>
      _settings?.playlistCover(playlist.uid, playlist.kind);

  Future<void> setPlaylistCover(YmPlaylist playlist, String? value) async {
    _settings?.setPlaylistCover(playlist.uid, playlist.kind, value);
    await _settings?.flush();
    bumpLibrary();
  }

  /// Время до остановки по таймеру сна (`null`, если таймер не задан).
  Duration? get sleepRemaining {
    final at = _sleepAt;
    if (at == null) return null;
    final left = at.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  bool get sleepAtTrackEnd => _sleepAtTrackEnd;
  bool get sleepActive => _sleepAt != null || _sleepAtTrackEnd;

  /// Выбранный вариант таймера: `null` — выключен, [Duration.zero] — после
  /// текущего трека, положительное значение — минуты до остановки.
  Duration? get sleepChoice => _sleepChoice;

  /// Таймер сна: `null` — выключить, [Duration.zero] — после текущего трека.
  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepChoice = duration;
    _sleepAtTrackEnd = false;
    if (duration != null) {
      if (duration <= Duration.zero) {
        _sleepAtTrackEnd = true;
      } else {
        _sleepAt = DateTime.now().add(duration);
        _sleepTimer = Timer(duration, _sleepNow);
      }
    }
    notifyListeners();
  }

  void _sleepNow() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepChoice = null;
    _sleepAtTrackEnd = false;
    unawaited(_player.pause());
    notifyListeners();
  }

  /// Ставит трек сразу после текущего.
  Future<void> playNext(YmTrack track) async {
    if (queue.any((t) => t.trackId == track.trackId)) return;
    if (queue.isEmpty) {
      await playQueue([track], 0);
      return;
    }
    queue.insert(index + 1, track);
    _preShuffle = null;
    notifyListeners();
  }

  /// Добавляет трек в конец очереди.
  Future<void> addToQueue(YmTrack track) async {
    if (queue.any((t) => t.trackId == track.trackId)) return;
    if (queue.isEmpty) {
      await playQueue([track], 0);
      return;
    }
    queue.add(track);
    _preShuffle = null;
    notifyListeners();
  }

  void setWaveFilters(WaveFilters filters) {
    if (filters == waveFilters) return;
    waveFilters = filters;
    waveFiltersRevision++;
    // Язык задаётся сидом при создании сессии Rotor, поэтому старую сессию
    // закрываем: следующая партия начнётся уже с новым языком.
    _waveSessionId = null;
    _waveBatchId = null;
    _settings?.setWaveFilters(filters);
    notifyListeners();
  }

  /// Применяет оформление плеера и сохраняет его в настройках.
  ///
  /// Вызывается из листа «Оформление плеера» на каждый сдвиг ползунка,
  /// поэтому сравнение с текущим значением отсекает лишние перерисовки.
  void setPlayerStyle(PlayerStyle style) {
    if (style == playerStyle) return;
    playerStyle = style;
    _settings?.setPlayerStyle(style);
    notifyListeners();
  }

  /// Включает/выключает статус Discord и запоминает Application ID.
  void setDiscordSettings({bool? enabled, String? appId}) {
    final nextEnabled = enabled ?? discordEnabled;
    final nextId = (appId ?? discordAppId).trim();
    if (nextEnabled == discordEnabled && nextId == discordAppId) return;
    discordEnabled = nextEnabled;
    discordAppId = nextId;
    _settings?.setDiscord(enabled: nextEnabled, appId: nextId);
    unawaited(
      DiscordPresence.instance.configure(enabled: nextEnabled, appId: nextId),
    );
    notifyListeners();
  }

  void bumpLibrary() {
    libraryRevision++;
    notifyListeners();
  }

  Future<void> _restoreSettings() async {
    final settings = await AppSettings.load();
    if (settings == null || _disposed) return;
    _settings = settings;
    waveFilters = settings.waveFilters;
    playerStyle = settings.playerStyle;
    discordEnabled = settings.discordEnabled;
    discordAppId = settings.discordAppId;
    unawaited(
      DiscordPresence.instance.configure(
        enabled: discordEnabled,
        appId: discordAppId,
      ),
    );
    final saved = settings.volume;
    volume = saved;
    _lastAudible = saved > 0.01 ? saved : 1.0;
    if (!_systemVolume.available) {
      await _player.setVolume(saved);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> loadLikes() async {
    if (uid == 0) return;
    try {
      final list = await api.likedTracks(uid);
      likedIds
        ..clear()
        ..addAll(list.map((t) => t.trackId));
    } catch (e) {
      await diagLog('LIKES_LOAD_ERROR $e');
    }
    try {
      final albums = await api.likedAlbums(uid);
      likedAlbumIds
        ..clear()
        ..addAll(albums.map((a) => a.id));
    } catch (e) {
      await diagLog('LIKED_ALBUMS_ERROR $e');
    }
    try {
      final artists = await api.likedArtists(uid);
      likedArtistIds
        ..clear()
        ..addAll(artists.map((a) => a.id));
    } catch (e) {
      await diagLog('LIKED_ARTISTS_ERROR $e');
    }
    notifyListeners();
  }

  Future<void> toggleAlbumLike(int id) async {
    if (uid == 0) return;
    final wasLiked = likedAlbumIds.contains(id);
    if (wasLiked) {
      likedAlbumIds.remove(id);
    } else {
      likedAlbumIds.add(id);
    }
    notifyListeners();
    try {
      await api.setAlbumLiked(uid, id, liked: !wasLiked);
      await diagLog('ALBUM_LIKE ${wasLiked ? 'REMOVE' : 'ADD'} $id');
      bumpLibrary();
    } catch (e) {
      if (wasLiked) {
        likedAlbumIds.add(id);
      } else {
        likedAlbumIds.remove(id);
      }
      error = 'Не удалось изменить коллекцию альбомов';
      notifyListeners();
      await diagLog('ALBUM_LIKE_ERROR $e');
    }
  }

  Future<void> toggleArtistLike(int id) async {
    if (uid == 0) return;
    final wasLiked = likedArtistIds.contains(id);
    if (wasLiked) {
      likedArtistIds.remove(id);
    } else {
      likedArtistIds.add(id);
    }
    notifyListeners();
    try {
      await api.setArtistLiked(uid, id, liked: !wasLiked);
      await diagLog('ARTIST_LIKE ${wasLiked ? 'REMOVE' : 'ADD'} $id');
      bumpLibrary();
    } catch (e) {
      if (wasLiked) {
        likedArtistIds.add(id);
      } else {
        likedArtistIds.remove(id);
      }
      error = 'Не удалось изменить коллекцию исполнителей';
      notifyListeners();
      await diagLog('ARTIST_LIKE_ERROR $e');
    }
  }

  Future<void> toggleLike(YmTrack track) async {
    if (uid == 0) return;
    final wasLiked = likedIds.contains(track.trackId);
    if (wasLiked) {
      likedIds.remove(track.trackId);
    } else {
      likedIds.add(track.trackId);
    }
    notifyListeners();
    try {
      if (wasLiked) {
        await api.unlikeTrack(uid, track);
      } else {
        await api.likeTrack(uid, track);
      }
      await diagLog('LIKE ${wasLiked ? 'REMOVE' : 'ADD'} ${track.trackId}');
      if (waveMode && current?.trackId == track.trackId) {
        unawaited(_feedback(wasLiked ? 'unlike' : 'like'));
      }
      bumpLibrary();
    } catch (e) {
      if (wasLiked) {
        likedIds.add(track.trackId);
      } else {
        likedIds.remove(track.trackId);
      }
      error = 'Не удалось изменить «Мне нравится»';
      notifyListeners();
      await diagLog('LIKE_ERROR $e');
    }
  }

  Future<void> playQueue(
    List<YmTrack> tracks,
    int start, {
    bool wave = false,
  }) async {
    if (tracks.isEmpty) return;
    await diagLog('QUEUE_PLAY tracks=${tracks.length} start=$start wave=$wave');
    // Уходим с текущего трека потока — сообщаем об этом до замены очереди.
    unawaited(_reportLeave(finished: false));
    // Историю догружаем в фоне: ожидание файла задерживало первый звук.
    if (wave) unawaited(history.ensureLoaded());
    waveMode = wave;
    shuffle = false;
    _preShuffle = null;
    queue = List.of(tracks);
    index = start.clamp(0, queue.length - 1);
    if (wave) {
      _waveSessionId = _previewSessionId;
      _waveBatchId = _previewBatchId;
    } else {
      _waveSessionId = null;
      _waveBatchId = null;
    }
    _waveSeen
      ..clear()
      ..addAll(history.exclude())
      ..addAll(queue.map((t) => t.trackId));
    await _load();
  }

  void playAt(int i) {
    if (i < 0 || i >= queue.length) return;
    if (i != index) unawaited(_reportLeave(finished: false));
    index = i;
    _load();
  }

  void toggleShuffle() {
    if (queue.isEmpty) return;
    final cur = current;
    if (!shuffle) {
      _preShuffle = List.of(queue);
      final rest = queue.where((t) => t.trackId != cur?.trackId).toList()
        ..shuffle();
      queue = [?cur, ...rest];
      index = 0;
      shuffle = true;
    } else {
      final old = _preShuffle;
      if (old != null) {
        queue = List.of(old);
        final i = queue.indexWhere((t) => t.trackId == cur?.trackId);
        index = i < 0 ? 0 : i;
      }
      _preShuffle = null;
      shuffle = false;
    }
    notifyListeners();
  }

  void cycleRepeat() {
    repeatMode = PlayerRepeatMode
        .values[(repeatMode.index + 1) % PlayerRepeatMode.values.length];
    notifyListeners();
  }

  Future<void> dislikeCurrent() async {
    final t = current;
    if (t == null) return;
    if (uid != 0) {
      try {
        await api.dislikeTrack(uid, t);
      } catch (e) {
        await diagLog('DISLIKE_API_ERROR $e');
      }
    }
    if (waveMode) {
      unawaited(_feedback('dislike', seconds: _player.position.inSeconds));
    }
    _preShuffle?.removeWhere((x) => x.trackId == t.trackId);
    queue.removeAt(index);
    _waveSeen.remove(t.trackId);
    if (queue.isEmpty) {
      await _player.stop();
      index = 0;
      notifyListeners();
      return;
    }
    if (index >= queue.length) index = 0;
    if (waveMode && index >= queue.length - 2) {
      await _moreWave();
      if (index >= queue.length) index = 0;
    }
    await _load();
  }

  Future<void> playWave() async {
    await diagLog('WAVE_START');
    loading = true;
    error = null;
    notifyListeners();
    try {
      await history.ensureLoaded();
      final batch = await _waveStartFiltered(12, history.exclude());
      final tracks = batch.tracks;
      if (tracks.isEmpty) {
        error = 'Поток пуст';
        return;
      }
      // Старый поток закончился — фиксируем уход с текущего трека.
      unawaited(_reportLeave(finished: false));
      waveMode = true;
      shuffle = false;
      _preShuffle = null;
      queue = tracks;
      index = 0;
      _waveSessionId = batch.sessionId;
      _waveBatchId = batch.batchId;
      _waveSeen
        ..clear()
        ..addAll(history.exclude())
        ..addAll(tracks.map((t) => t.trackId));
      await _load();
    } catch (e) {
      error = 'Не удалось запустить поток: $e';
      await diagLog('WAVE_ERROR $e');
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Новая сессия потока без треков, которые уже звучали.
  ///
  /// Собирается миксером: Rotor-сессия плюс похожие треки и новинки.
  /// Повторы не допускаются ни на одном шаге — если свежих треков нет,
  /// лучше показать ошибку, чем снова включить вчерашний список.
  Future<YmWaveBatch> _waveStartFiltered(
    int target,
    List<String> exclude,
  ) async {
    await _settingsReady;
    final batch = await waveMixer.next(
      sessionId: null,
      exclude: exclude,
      keep: waveFilters.accepts,
      seeds: waveFilters.rotorSeeds,
      target: target,
      anchors: _waveAnchors(),
    );
    final fresh = batch.tracks
        .where((t) => !history.contains(t.trackId))
        .toList();
    await diagLog(
      'WAVE_PICK start n=${fresh.length} '
      'ids=${fresh.map((t) => t.trackId).join(',')}',
    );
    return YmWaveBatch(
      sessionId: batch.sessionId,
      batchId: batch.batchId,
      tracks: fresh,
      terminated: batch.terminated,
    );
  }

  /// Треки-ориентиры для поиска похожих: текущий и предыдущий.
  List<YmTrack> _waveAnchors() {
    final out = <YmTrack>[];
    final cur = current;
    if (cur != null) out.add(cur);
    for (var i = queue.length - 1; i >= 0 && out.length < 2; i--) {
      final t = queue[i];
      if (out.every((x) => x.trackId != t.trackId)) out.add(t);
    }
    return out;
  }

  /// Свежее превью «Моего потока» для главной и экрана «Все».
  Future<List<YmTrack>> wavePreview({int target = 12}) async {
    await history.ensureLoaded();
    final batch = await _waveStartFiltered(target, history.exclude());
    _previewSessionId = batch.sessionId;
    _previewBatchId = batch.batchId;
    return batch.tracks;
  }

  Future<void> _load() async {
    final t = current;
    if (t == null) return;
    final token = ++_loadToken;
    // Закрываем предыдущее прослушивание реальной позицией плеера.
    final previous = _statsSession;
    if (previous != null) {
      final pos = _player.position > _lastPos ? _player.position : _lastPos;
      previous.finish(seconds: pos.inSeconds);
      _statsSession = null;
    }
    _switching = true;
    _lastPos = Duration.zero;
    loading = true;
    error = null;
    notifyListeners();
    try {
      var url = await _streamFor(t);
      if (token != _loadToken) return;
      try {
        await _player.setUrl(url);
      } catch (_) {
        // Ссылка могла истечь — один раз пробуем получить свежую.
        url = await _streamFor(t, refresh: true);
        if (token != _loadToken) return;
        await _player.setUrl(url);
      }
      if (token != _loadToken) return;
      if (!_systemVolume.available) {
        await _player.setVolume(volume);
      }
      _startedAt = DateTime.now();
      unawaited(_player.play());
      final session = stats.begin(t);
      _statsSession = session;
      if (t.albumId != null && (t.genre == null || t.genre!.isEmpty)) {
        unawaited(
          api.albumGenre(t.albumId!).then((genre) => session.setGenre(genre)),
        );
      }
      if (waveMode) {
        _waveSeen.add(t.trackId);
        unawaited(history.remember([t.trackId]));
        _feedbackTrackId = t.trackId;
        _feedbackDone = false;
        unawaited(_feedback('trackStarted'));
      }
      unawaited(diagLog('PLAY ${t.title} — ${t.artists}'));
      _loadErrorStreak = 0;
      _prefetchNext();
    } catch (e) {
      unawaited(diagLog('PLAY_ERROR $e'));
      if (token == _loadToken) {
        final skip =
            waveMode && _loadErrorStreak < 3 && !_disposed;
        if (skip) {
          _loadErrorStreak++;
          _waveSeen.add(t.trackId);
          unawaited(diagLog('PLAY_SKIP streak=$_loadErrorStreak'));
          Future<void>.microtask(() async {
            if (!_disposed) await next(auto: true);
          });
        } else {
          error = 'Не удалось воспроизвести: $e';
        }
      }
    } finally {
      if (token == _loadToken) {
        loading = false;
        _switching = false;
        notifyListeners();
      }
    }
  }

  /// Ссылка на поток из кэша или запросом. Повторные вызовы для одного
  /// трека объединяются, чтобы не дублировать сеть.
  Future<String> _streamFor(YmTrack track, {bool refresh = false}) {
    final key = track.trackId;
    if (!refresh) {
      final hit = _streamCache[key];
      if (hit != null && !hit.expired) return Future<String>.value(hit.url);
      final pending = _streamPending[key];
      if (pending != null) return pending;
    }
    final future = api.streamUrl(track);
    _streamPending[key] = future;
    future
        .then((url) {
          if (_streamCache.length >= _streamCacheLimit) {
            _streamCache.remove(_streamCache.keys.first);
          }
          _streamCache[key] = _CachedStream(
            url,
            DateTime.now().add(_streamTtl),
          );
        })
        .whenComplete(() {
          if (identical(_streamPending[key], future)) {
            _streamPending.remove(key);
          }
        });
    return future;
  }

  /// Подогревает ссылку на трек, чтобы включение было почти мгновенным.
  void warmStream(YmTrack track) {
    final hit = _streamCache[track.trackId];
    if (hit != null && !hit.expired) return;
    if (_streamPending.containsKey(track.trackId)) return;
    unawaited(
      _streamFor(track).then<void>((_) {}).catchError((Object e) {
        unawaited(diagLog('WARM_ERROR ${track.trackId} $e'));
      }),
    );
  }

  void _prefetchNext() {
    if (queue.length < 2) return;
    final cur = current;
    final steps = queue.length >= 3 ? 2 : 1;
    for (var step = 1; step <= steps; step++) {
      final next = queue[(index + step) % queue.length];
      if (next.trackId == cur?.trackId) continue;
      warmStream(next);
    }
  }

  Future<void> _feedback(String type, {int? seconds, YmTrack? track}) async {
    if (!waveMode || _waveSessionId == null) return;
    final t = track ?? current;
    if (t == null) return;
    await api.waveFeedback(
      _waveSessionId!,
      batchId: _waveBatchId,
      type: type,
      track: t,
      seconds: seconds ?? _player.position.inSeconds,
    );
  }

  /// Сообщает Rotor-сессии, что трек покинут.
  ///
  /// Ранний уход (пользователь переключил или выбрал другой трек) — это
  /// `skip` с фактически прослушанным временем; дослушанный почти до конца
  /// трек — `trackFinished`. Такая разница помогает «Моей волне» точнее
  /// понимать вкус, а не считать любой переход негативом.
  Future<void> _reportLeave({required bool finished}) async {
    if (!waveMode || _waveSessionId == null || _feedbackDone) return;
    final t = current;
    if (t == null || _feedbackTrackId != t.trackId) return;
    _feedbackDone = true;
    final played = _player.position > _lastPos ? _player.position : _lastPos;
    final duration = _player.duration ?? t.duration;
    final type = waveLeaveType(
      played: played,
      duration: duration,
      finished: finished,
    );
    await api.waveFeedback(
      _waveSessionId!,
      batchId: _waveBatchId,
      type: type,
      track: t,
      seconds: played.inSeconds,
    );
    await diagLog(
      'FEEDBACK $type track=${t.trackId} played=${played.inSeconds}s',
    );
  }

  Future<void> _moreWave() async {
    if (_waveFetching) return;
    _waveFetching = true;
    await _settingsReady;
    await history.ensureLoaded();
    final excluded = <String>{..._waveSeen, ...queue.map((t) => t.trackId)};
    try {
      final batch = await waveMixer.next(
        sessionId: _waveSessionId,
        exclude: excluded,
        keep: waveFilters.accepts,
        seeds: waveFilters.rotorSeeds,
        target: 10,
        anchors: _waveAnchors(),
      );
      _waveSessionId = batch.sessionId;
      _waveBatchId = batch.batchId ?? _waveBatchId;
      final fresh = batch.tracks
          .where(
            (t) =>
                !_waveSeen.contains(t.trackId) &&
                !queue.any((q) => q.trackId == t.trackId),
          )
          .toList();
      if (fresh.isEmpty) {
        await diagLog('WAVE_MORE_EMPTY queue=${queue.length}');
        return;
      }
      _waveSeen.addAll(fresh.map((t) => t.trackId));
      queue = [...queue, ...fresh];
      await diagLog(
        'WAVE_MORE added=${fresh.length} queue=${queue.length} '
        'ids=${fresh.map((t) => t.trackId).join(',')}',
      );
      notifyListeners();
    } catch (e) {
      await diagLog('WAVE_MORE_ERROR $e');
    } finally {
      _waveFetching = false;
    }
  }

  void toggle() {
    if (_player.playing) {
      _player.pause();
    } else {
      if (_player.processingState == ProcessingState.completed) {
        _player.seek(Duration.zero);
      }
      _player.play();
    }
    notifyListeners();
  }

  Future<void> next({bool auto = false}) async {
    if (queue.isEmpty) return;
    await diagLog('NEXT auto=$auto index=$index queue=${queue.length}');
    if (auto && repeatMode == PlayerRepeatMode.one && !waveMode) {
      final track = current;
      if (track != null) {
        _statsSession?.finish(
          seconds: (_player.duration ?? track.duration).inSeconds,
          completed: true,
        );
        _statsSession = stats.begin(track);
      }
      await _player.seek(Duration.zero);
      unawaited(_player.play());
      _startedAt = DateTime.now();
      return;
    }
    if (auto &&
        !waveMode &&
        index >= queue.length - 1 &&
        repeatMode != PlayerRepeatMode.all) {
      return;
    }
    if (!auto &&
        index >= queue.length - 1 &&
        repeatMode != PlayerRepeatMode.all &&
        !waveMode) {
      return;
    }
    if (waveMode) {
      unawaited(_reportLeave(finished: auto));
    }
    if (waveMode && index >= queue.length - 4) {
      // Догружаем следующую партию в фоне, не задерживая переключение.
      unawaited(_moreWave());
    }
    index = (index + 1) % queue.length;
    await _load();
  }

  Future<void> prev() async {
    if (queue.isEmpty) return;
    // Как в Spotify: сначала перематываем текущий трек в начало.
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    unawaited(_reportLeave(finished: false));
    index = (index - 1 + queue.length) % queue.length;
    await _load();
  }

  Future<void> seek(Duration d) async {
    await diagLog('SEEK ${d.inMilliseconds}ms duration=${_player.duration}');
    await _player.seek(d);
    _lastPos = d;
    _syncDiscord();
  }

  Future<void> setVolume(double v) async {
    final target = v.clamp(0.0, 1.0);
    volume = target;
    _rememberAudible(target);
    notifyListeners();
    if (_systemVolume.available) {
      await _systemVolume.write(target);
    } else {
      await _player.setVolume(target);
      _settings?.setVolume(target);
    }
  }

  /// Кнопка «динамик»: выключает звук и возвращает прежний уровень.
  Future<void> toggleMute() async {
    if (volume <= 0.001) {
      await setVolume(_lastAudible <= 0.001 ? 1.0 : _lastAudible);
    } else {
      _rememberAudible(volume);
      await setVolume(0);
    }
  }

  void _rememberAudible(double v) {
    if (v > 0.01) _lastAudible = v.clamp(0.0, 1.0);
  }

  Future<void> _initSystemVolume() async {
    final v = await _systemVolume.read();
    if (_disposed || v == null) return;
    volume = v.clamp(0.0, 1.0);
    _rememberAudible(volume);
    notifyListeners();
  }

  void _onSystemVolume(double v) {
    if (_disposed) return;
    final next = v.clamp(0.0, 1.0);
    if ((next - volume).abs() < 0.004) return;
    volume = next;
    _rememberAudible(volume);
    notifyListeners();
  }

  /// Любое изменение состояния плеера может означать новый трек, паузу или
  /// перемотку — синхронизируем статус Discord. Сама отправка троттлится.
  @override
  void notifyListeners() {
    super.notifyListeners();
    _syncDiscord();
  }

  void _syncDiscord() {
    if (_disposed || !discordEnabled || discordAppId.isEmpty) return;
    final track = current;
    if (track == null) return;
    DiscordPresence.instance.sync(
      title: track.title,
      artists: track.artists,
      coverUrl: track.coverUrl('400x400'),
      position: _lastPos,
      duration: _player.duration ?? track.duration,
      playing: playing,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(DiscordPresence.instance.clear());
    _sleepTimer?.cancel();
    final pos = _player.position > _lastPos ? _player.position : _lastPos;
    _statsSession?.finish(seconds: pos.inSeconds);
    _statsSession = null;
    unawaited(stats.flush());
    unawaited(_settings?.flush() ?? Future<void>.value());
    _volumeSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}

class _CachedStream {
  const _CachedStream(this.url, this.validUntil);

  final String url;
  final DateTime validUntil;

  bool get expired => DateTime.now().isAfter(validUntil);
}
