import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'player_style.dart';
import 'wave_filters.dart';

/// Небольшой файл настроек рядом с сессией: громкость, фильтры потока и
/// другие мелочи, которые должны переживать перезапуск приложения.
class AppSettings {
  AppSettings._(this._file, this._data);

  final File _file;
  final Map<String, dynamic> _data;
  Timer? _saveTimer;

  /// [file] подменяет путь к файлу — так настройки проверяются в тестах.
  static Future<AppSettings?> load({File? file}) async {
    try {
      if (file == null) {
        final dir = await getApplicationSupportDirectory();
        final folder = Directory('${dir.path}/ymusic');
        if (!await folder.exists()) await folder.create(recursive: true);
        file = File('${folder.path}/settings.json');
      } else {
        final folder = file.parent;
        if (!await folder.exists()) await folder.create(recursive: true);
      }
      var data = <String, dynamic>{};
      if (await file.exists()) {
        try {
          final raw = await file.readAsString();
          if (raw.trim().isNotEmpty) {
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              data = decoded.cast<String, dynamic>();
            }
          }
        } catch (_) {
          // Битый файл — начинаем с настроек по умолчанию.
          data = <String, dynamic>{};
        }
      }
      return AppSettings._(file, data);
    } catch (_) {
      return null;
    }
  }

  double get volume {
    final value = _data['volume'];
    if (value is num) return value.toDouble().clamp(0.0, 1.0);
    return 1.0;
  }

  WaveFilters get waveFilters {
    final raw = _data['waveFilters'];
    if (raw is Map) return WaveFilters.fromJson(raw.cast<String, dynamic>());
    return const WaveFilters();
  }

  PlayerStyle get playerStyle {
    final raw = _data['playerStyle'];
    if (raw is Map) return PlayerStyle.fromJson(raw.cast<String, dynamic>());
    return PlayerStyle.defaults;
  }

  bool get discordEnabled => _data['discordEnabled'] == true;

  /// Локальные обложки плейлистов: ключ `uid:kind`, значение с префиксом
  /// `file:` (свой файл) или `ym:` (URI обложки из каталога Яндекса).
  /// Яндекс не даёт API на смену обложки плейлиста, поэтому настройка
  /// локальная и переживает перезапуск приложения.
  String? playlistCover(int uid, int kind) {
    final raw = _data['playlistCovers'];
    if (raw is! Map) return null;
    final value = raw['$uid:$kind'];
    return value is String && value.isNotEmpty ? value : null;
  }

  void setPlaylistCover(int uid, int kind, String? value) {
    final raw = _data['playlistCovers'];
    final covers = <String, String>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.key is String && entry.value is String) {
          covers[entry.key as String] = entry.value as String;
        }
      }
    }
    if (value == null || value.isEmpty) {
      covers.remove('$uid:$kind');
    } else {
      covers['$uid:$kind'] = value;
    }
    if (covers.isEmpty) {
      _data.remove('playlistCovers');
    } else {
      _data['playlistCovers'] = covers;
    }
    _scheduleSave();
  }

  String get discordAppId {
    final raw = _data['discordAppId'];
    if (raw is String) return raw.trim();
    return '';
  }

  void setVolume(double value) {
    _data['volume'] = value.clamp(0.0, 1.0);
    _scheduleSave();
  }

  void setWaveFilters(WaveFilters filters) {
    _data['waveFilters'] = filters.toJson();
    _scheduleSave();
  }

  void setPlayerStyle(PlayerStyle style) {
    _data['playerStyle'] = style.toJson();
    _scheduleSave();
  }

  void setDiscord({required bool enabled, required String appId}) {
    _data['discordEnabled'] = enabled;
    _data['discordAppId'] = appId.trim();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await _file.writeAsString(jsonEncode(_data), flush: true);
    } catch (_) {
      // Настройки не критичны: при ошибке просто останутся в памяти.
    }
  }
}
