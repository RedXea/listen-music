// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/legacy.dart';

import 'diag.dart';

/// Настоящий полноэкранный режим для десктопа и «погружение» на Android.
///
/// На Windows/macOS/Linux окно разворачивается без рамки и заголовка поверх
/// всей панели задач, поэтому светомузыка занимает весь монитор. На Android
/// прячем системные панели.
class AppFullscreen {
  AppFullscreen._();

  static bool get desktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static bool _held = false;

  /// Запоминаем, что именно мы включили полноэкранный режим: при выходе
  /// возвращаем окно в прежний вид, а не «как получится».
  static bool get isHeld => _held;

  static Future<void> initialize() async {
    if (!desktop) return;
    try {
      await windowManager.ensureInitialized();
    } catch (e) {
      await diagLog('FULLSCREEN_INIT_ERROR $e');
    }
  }

  static Future<void> enter() async {
    if (_held) return;
    _held = true;
    if (desktop) {
      try {
        await windowManager.setFullScreen(true);
      } catch (e) {
        await diagLog('FULLSCREEN_ENTER_ERROR $e');
        _held = false;
      }
      return;
    }
    if (Platform.isAndroid) {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } catch (e) {
        await diagLog('FULLSCREEN_ENTER_ERROR $e');
      }
    }
  }

  static Future<void> exit() async {
    if (!_held) return;
    _held = false;
    if (desktop) {
      try {
        await windowManager.setFullScreen(false);
      } catch (e) {
        await diagLog('FULLSCREEN_EXIT_ERROR $e');
      }
      return;
    }
    if (Platform.isAndroid) {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } catch (e) {
        await diagLog('FULLSCREEN_EXIT_ERROR $e');
      }
    }
  }
}
