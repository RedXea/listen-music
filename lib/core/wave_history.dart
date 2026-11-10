import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diag.dart';

/// Персистентная история «Моего потока».
///
/// Хранит треки, которые уже звучали, чтобы после перезапуска приложения
/// поток не начинался с того же самого списка. Файл лежит рядом с сессией
/// и переживает перезапуск, но не покидает устройство.
class WaveHistory {
  /// Сколько треков помним всего.
  static const int maxEntries = 500;

  /// Сколько последних треков отправляем серверу как исключения.
  static const int excludeLimit = 300;

  final List<String> _ids = <String>[];
  final Set<String> _set = <String>{};
  Future<void>? _loading;
  Future<void> _tail = Future<void>.value();

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final raw = jsonDecode(await file.readAsString());
      final list = raw is Map ? raw['tracks'] : raw;
      if (list is! List) return;
      for (final entry in list) {
        final id = '$entry';
        if (id.isEmpty || id == 'null') continue;
        if (_set.add(id)) _ids.add(id);
      }
      _trim();
      await diagLog('WAVE_HISTORY loaded=${_ids.length}');
    } catch (e) {
      await diagLog('WAVE_HISTORY_LOAD_ERROR $e');
    }
  }

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/ymusic');
    if (!await folder.exists()) await folder.create(recursive: true);
    return File('${folder.path}/wave_history.json');
  }

  bool contains(String id) => _set.contains(id);

  /// Последние прослушанные треки — их не предлагаем снова.
  List<String> exclude({int limit = excludeLimit}) {
    if (_ids.length <= limit) return List<String>.of(_ids);
    return _ids.sublist(_ids.length - limit);
  }

  /// Запоминает треки как прослушанные. Повторный трек переезжает в конец.
  Future<void> remember(Iterable<String> ids) async {
    await ensureLoaded();
    var changed = false;
    for (final id in ids) {
      if (id.isEmpty || id == 'null') continue;
      if (_set.add(id)) {
        _ids.add(id);
      } else {
        _ids.remove(id);
        _ids.add(id);
      }
      changed = true;
    }
    if (!changed) return;
    _trim();
    await _save();
  }

  void _trim() {
    while (_ids.length > maxEntries) {
      final removed = _ids.removeAt(0);
      _set.remove(removed);
    }
  }

  Future<void> _save() {
    final snapshot = List<String>.of(_ids);
    return _tail = _tail.then((_) async {
      try {
        final file = await _file();
        await file.writeAsString(jsonEncode({'tracks': snapshot}), flush: true);
      } catch (e) {
        await diagLog('WAVE_HISTORY_SAVE_ERROR $e');
      }
    });
  }

  Future<void> clear() async {
    await ensureLoaded();
    _ids.clear();
    _set.clear();
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (e) {
      await diagLog('WAVE_HISTORY_CLEAR_ERROR $e');
    }
  }
}
