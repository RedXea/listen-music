import 'dart:async';

import 'diag.dart';
import 'models.dart';
import 'wave_filters.dart';
import 'wave_history.dart';
import 'wave_mixer.dart';
import 'ym_api.dart';

/// Бесконечная лента «Моего потока» для списков.
///
/// Держит сессию радио и накопленную очередь. Следующая партия грузится
/// заранее ([prefetch]), поэтому при прокрутке список продолжается без
/// ожидания сети. Если сессия закончилась, автоматически открывается новая —
/// поэтому список можно листать без конца.
class WaveFeed {
  WaveFeed({
    required this.api,
    required this.history,
    WaveMixer? mixer,
    WaveFilters Function()? filters,
    Iterable<YmTrack> seed = const [],
  }) : filters = filters ?? _defaultFilters {
    _mixer = mixer;
    for (final t in seed) {
      if (_seen.add(t.trackId)) tracks.add(t);
    }
  }

  static WaveFilters _defaultFilters() => const WaveFilters();

  final YmApi api;
  final WaveHistory history;
  final WaveFilters Function() filters;
  WaveMixer? _mixer;

  /// Общий миксер с плеером, чтобы кэш новинок не дублировался.
  WaveMixer get mixer =>
      _mixer ??= WaveMixer(api: api, history: history);

  final Set<String> _seen = <String>{};
  final List<YmTrack> tracks = <YmTrack>[];

  String? _sessionId;
  String? _batchId;
  String _seedKey = '';
  bool _seeded = false;

  Future<List<YmTrack>>? _inFlight;
  List<YmTrack>? _ready;
  bool _readyConsumed = false;

  /// Сколько всего треков уже выдала лента.
  int get length => tracks.length;

  /// Следующая партия. Если она уже загружена в фоне, отдаём сразу.
  Future<List<YmTrack>> next({int target = 20}) {
    final ready = _ready;
    if (ready != null) {
      _ready = null;
      return Future<List<YmTrack>>.value(ready);
    }
    final pending = _inFlight;
    if (pending != null) {
      _readyConsumed = true;
      return pending;
    }
    return _start(target, prefetch: false);
  }

  /// Заранее тянет следующую партию, чтобы прокрутка была мгновенной.
  void prefetch({int target = 20}) {
    if (_ready != null || _inFlight != null) return;
    _readyConsumed = false;
    unawaited(_start(target, prefetch: true));
  }

  Future<List<YmTrack>> _start(int target, {required bool prefetch}) {
    final future = _fetch(target);
    _inFlight = future;
    future
        .then((list) {
          // Результат фоновой загрузки сохраняем, если его ещё никто не забрал.
          if (prefetch && !_readyConsumed) _ready = list;
        })
        .whenComplete(() {
          if (identical(_inFlight, future)) _inFlight = null;
        });
    return future;
  }

  Future<List<YmTrack>> _fetch(int target) async {
    if (target <= 0) return const <YmTrack>[];
    if (!_seeded) {
      await history.ensureLoaded();
      _seen.addAll(history.exclude());
      _seeded = true;
    } else {
      // Пока список листали, часть треков уже могла прозвучать.
      await history.ensureLoaded();
      _seen.addAll(history.exclude());
    }

    final out = <YmTrack>[];
    final active = filters();
    // Язык задаётся сидом при создании сессии: если настройки поменялись,
    // открываем новую сессию, иначе продолжится прежняя выборка.
    final seedKey = active.rotorSeeds.join(',');
    if (seedKey != _seedKey) {
      _seedKey = seedKey;
      _sessionId = null;
    }
    // Одна партия за раз: список показывает треки сразу, а следующая
    // партия уже греется в prefetch.
    YmWaveBatch batch;
    try {
      batch = await mixer.next(
        sessionId: _sessionId,
        exclude: _seen,
        keep: active.accepts,
        seeds: active.rotorSeeds,
        target: target,
        anchors: tracks.isEmpty ? const <YmTrack>[] : <YmTrack>[tracks.last],
      );
      _sessionId = batch.sessionId ?? _sessionId;
    } catch (e) {
      await diagLog('WAVE_FEED_ERROR $e');
      return const <YmTrack>[];
    }

    _batchId = batch.batchId ?? _batchId;
    for (final t in batch.tracks) {
      if (_seen.add(t.trackId)) out.add(t);
    }

    if (batch.terminated || out.isEmpty) {
      // Текущая сессия исчерпана — в следующий раз откроем новую.
      _sessionId = null;
    }

    if (out.isNotEmpty) {
      tracks.addAll(out);
      await diagLog(
        'WAVE_FEED batch=${out.length} total=${tracks.length} '
        'session=$_batchId',
      );
    }
    return out;
  }
}
