import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'diag.dart';

/// Статус «слушает …» в Discord на Windows.
///
/// Связь с Discord идёт через нативный канал `listen/discord`: приложение
/// не тащит SDK и лишние DLL, а просто шлёт готовую активность в runner.
/// На других платформах интеграция молча выключена.
class DiscordPresence {
  DiscordPresence._();

  static final DiscordPresence instance = DiscordPresence._();

  static const MethodChannel _channel = MethodChannel('listen/discord');
  static const Duration _minGap = Duration(seconds: 4);

  bool _enabled = false;
  String _appId = '';
  String _signature = '';
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  _Activity? _pending;
  Timer? _timer;

  bool get supported => Platform.isWindows;

  bool get active => supported && _enabled && _appId.isNotEmpty;

  bool get enabled => _enabled;

  String get appId => _appId;

  /// Включает или выключает присутствие. Пустой Application ID просто
  /// отключает интеграцию — без ошибок и повторных попыток.
  Future<void> configure({required bool enabled, required String appId}) async {
    final next = appId.trim();
    _enabled = enabled;
    _appId = next;
    _signature = '';
    _pending = null;
    _timer?.cancel();
    _timer = null;
    _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
    if (!supported) return;
    try {
      if (_enabled && next.isNotEmpty) {
        await _channel.invokeMethod<void>('enable', {'appId': next});
      } else {
        await _channel.invokeMethod<void>('disable');
      }
    } on MissingPluginException {
      // Сборка без нативного канала (например, старая версия runner'а).
    } catch (e) {
      unawaited(diagLog('DISCORD_CONFIGURE_ERROR $e'));
    }
  }

  /// Отправляет текущий трек в Discord. Вызывается на каждое изменение
  /// состояния плеера; одинаковые состояния и частые обновления отсекаются,
  /// чтобы не упереться в лимит Discord (5 обновлений за 20 секунд).
  void sync({
    required String title,
    required String artists,
    required String coverUrl,
    required Duration position,
    required Duration? duration,
    required bool playing,
  }) {
    if (!active || title.isEmpty) return;
    // Позиция в сигнатуре — с шагом 30 секунд: перемотка обновляет
    // прогресс-бар в статусе, а обычное воспроизведение ничего не шлёт.
    final signature =
        '$title\u0000$artists\u0000$playing\u0000${position.inSeconds ~/ 30}';
    if (signature == _signature) return;
    _signature = signature;
    _pending = _Activity(
      title: title,
      artists: artists,
      coverUrl: coverUrl,
      position: position,
      duration: duration,
      playing: playing,
    );
    _schedule();
  }

  Future<void> clear() async {
    _signature = '';
    _pending = null;
    _timer?.cancel();
    _timer = null;
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Нативной части нет — и чистить нечего.
    } catch (e) {
      unawaited(diagLog('DISCORD_CLEAR_ERROR $e'));
    }
  }

  void _schedule() {
    if (_timer != null) return;
    final wait = _lastSent.add(_minGap).difference(DateTime.now());
    if (wait > Duration.zero) {
      _timer = Timer(wait, _flush);
      return;
    }
    _flush();
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    final activity = _pending;
    if (activity == null || !active) return;
    _pending = null;
    _lastSent = DateTime.now();
    unawaited(_send(activity));
  }

  Future<void> _send(_Activity activity) async {
    final now = DateTime.now();
    final json = <String, dynamic>{
      'details': _clip(activity.title),
      'state': _clip(
        activity.artists.isEmpty ? 'Listen Music' : activity.artists,
      ),
      'instance': false,
    };

    final assets = <String, dynamic>{};
    if (activity.coverUrl.isNotEmpty &&
        utf8.encode(activity.coverUrl).length <= 256) {
      assets['large_image'] = activity.coverUrl;
    }
    assets['large_text'] = _clip(activity.title);
    json['assets'] = assets;

    final duration = activity.duration;
    if (activity.playing && duration != null && duration > Duration.zero) {
      var position = activity.position;
      if (position > duration) position = duration;
      final start = now.subtract(position);
      final end = start.add(duration);
      json['timestamps'] = <String, dynamic>{
        'start': start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
      };
    }

    try {
      await _channel.invokeMethod<void>('update', {
        'activity': jsonEncode(json),
      });
    } on MissingPluginException {
      // Нативной части нет — молча живём дальше.
    } catch (e) {
      unawaited(diagLog('DISCORD_UPDATE_ERROR $e'));
    }
  }

  /// Discord принимает не больше 128 байт на `details`/`state`. Режем по
  /// границе UTF-8 символа, иначе кириллица ломается на середине.
  String _clip(String value, [int maxBytes = 128]) {
    if (utf8.encode(value).length <= maxBytes) return value;
    final buffer = StringBuffer();
    var used = 0;
    for (final rune in value.runes) {
      final symbol = String.fromCharCode(rune);
      final length = utf8.encode(symbol).length;
      if (used + length > maxBytes - 3) break;
      buffer.write(symbol);
      used += length;
    }
    buffer.write('…');
    return buffer.toString();
  }
}

class _Activity {
  const _Activity({
    required this.title,
    required this.artists,
    required this.coverUrl,
    required this.position,
    required this.duration,
    required this.playing,
  });

  final String title;
  final String artists;
  final String coverUrl;
  final Duration position;
  final Duration? duration;
  final bool playing;
}
