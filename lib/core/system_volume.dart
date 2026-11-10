import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Системная громкость Android (поток `STREAM_MUSIC`).
///
/// Позволяет держать ползунок в плеере синхронным с кнопками громкости
/// телефона в обе стороны: изменения из системы приходят потоком [changes],
/// а движения ползунка пишутся обратно в систему через [write].
class SystemVolume {
  SystemVolume._();

  static final SystemVolume instance = SystemVolume._();

  static const MethodChannel _methods = MethodChannel('listen/system_volume');
  static const EventChannel _events = EventChannel(
    'listen/system_volume/events',
  );

  /// На остальных платформах громкость регулируется внутри плеера.
  bool get available => Platform.isAndroid;

  Future<double?> read() async {
    if (!available) return null;
    try {
      final value = await _methods.invokeMethod<num>('get');
      return value?.toDouble();
    } catch (_) {
      return null;
    }
  }

  Future<bool> write(double value, {bool showUi = false}) async {
    if (!available) return false;
    try {
      final ok = await _methods.invokeMethod<bool>('set', {
        'value': value.clamp(0.0, 1.0),
        'showUi': showUi,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Изменения системной громкости (0…1), в том числе с кнопок телефона.
  Stream<double> get changes {
    if (!available) return const Stream<double>.empty();
    return _events.receiveBroadcastStream().map((event) {
      if (event is num) return event.toDouble().clamp(0.0, 1.0);
      return 0.0;
    });
  }
}
