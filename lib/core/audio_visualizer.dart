import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'diag.dart';

/// Один кадр спектра воспроизводимого трека.
///
/// Значения нормированы в 0…1 и приходят прямо из системного Visualizer,
/// то есть отражают реальный звук, а не рассчитанный темп.
class AudioLevels {
  const AudioLevels({
    this.bass = 0,
    this.mid = 0,
    this.high = 0,
    this.level = 0,
    this.beat = 0,
    this.error,
  });

  final double bass;
  final double mid;
  final double high;
  final double level;

  /// Сила удара, найденного на стороне Android прямо в аудиопотоке.
  ///
  /// 0 — удара нет, 1 — максимальный. Благодаря этому фон вспыхивает
  /// в момент реального басового удара, а не по сглаженной огибающей.
  final double beat;
  final String? error;
}

/// Мост к `android.media.audiofx.Visualizer`.
///
/// Работает только на Android: остальные платформы получают `false`
/// и фон плеера переходит в спокойный режим без ложного «ритма».
class AudioVisualizer {
  AudioVisualizer._();

  static final AudioVisualizer instance = AudioVisualizer._();

  static const MethodChannel _method = MethodChannel('listen/visualizer');
  static const EventChannel _events = EventChannel('listen/visualizer/events');

  final StreamController<AudioLevels> _controller =
      StreamController<AudioLevels>.broadcast();
  StreamSubscription<dynamic>? _subscription;
  int _session = -1;

  Stream<AudioLevels> get levels => _controller.stream;

  bool get isRunning => _session > 0;

  Future<bool> start(int sessionId) async {
    final windows = Platform.isWindows;
    if (windows) {
      if (_session > 0) return true;
    } else {
      if (!Platform.isAndroid || sessionId <= 0) return false;
      if (_session == sessionId) return true;
    }
    _listen();
    try {
      final ok =
          await _method.invokeMethod<bool>('start', windows ? 0 : sessionId) ??
          false;
      if (ok) {
        _session = windows ? 1 : sessionId;
        await diagLog(
          windows
              ? 'VISUALIZER system loopback'
              : 'VISUALIZER session=$sessionId',
        );
      } else {
        await diagLog('VISUALIZER unavailable session=$sessionId');
      }
      return ok;
    } on PlatformException catch (e) {
      await diagLog('VISUALIZER_ERROR ${e.code} ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stop() async {
    if (!Platform.isAndroid && !Platform.isWindows) return;
    final wasRunning = _session > 0;
    _session = -1;
    if (!wasRunning) return;
    try {
      await _method.invokeMethod<void>('stop');
    } catch (_) {
      // Плеер закрывается — ошибку останавливать нечего.
    }
  }

  void _listen() {
    if (_subscription != null) return;
    _subscription = _events.receiveBroadcastStream().listen(
      (event) {
        if (event is! Map) return;
        final error = event['error'];
        if (error != null) {
          _session = -1;
          _controller.add(AudioLevels(error: '$error'));
          diagLog('VISUALIZER_STREAM_ERROR $error');
          return;
        }
        double read(String key) {
          final value = event[key];
          if (value is num) return value.toDouble().clamp(0.0, 1.0);
          return 0;
        }

        _controller.add(
          AudioLevels(
            bass: read('bass'),
            mid: read('mid'),
            high: read('high'),
            level: read('level'),
            beat: read('beat'),
          ),
        );
      },
      onError: (Object e) {
        _controller.add(AudioLevels(error: '$e'));
        diagLog('VISUALIZER_STREAM_ERROR $e');
      },
      cancelOnError: false,
    );
  }
}
