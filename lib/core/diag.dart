import 'dart:io';

/// Простой файловый лог для диагностики.
///
/// Записи идут строго по очереди: параллельные `writeAsString` в режиме
/// добавления перемешивают байты, и в логе появляются обрывки строк.
Future<void> _tail = Future<void>.value();

Future<void> diagLog(String msg) async {
  _tail = _tail.then((_) async {
    try {
      final dir = Platform.isWindows
          ? 'D:\\Music\\yandex_music_player'
          : Directory.systemTemp.path;
      final f = File('$dir/ym_runtime.log');
      await f.writeAsString(
        '${DateTime.now().toIso8601String()} $msg\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // лог не должен ронять приложение
    }
  });
  return _tail;
}
