// Лендинг Listen Music: статическая страница + скачивание сборок + счётчик.
//
// Запуск:
//   dart run server/download_server.dart
//   PORT=8080 HOST=0.0.0.0 dart run server/download_server.dart
//
// Счётчик хранится в site/stats.json и увеличивается только при реальном
// скачивании (GET /download/android и /download/windows), поэтому просмотры
// страницы его не накручивают.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _androidPath = 'downloads/ListenMusic.apk';
const _windowsPath = 'downloads/ListenMusic-windows.zip';

late final Directory _publicDir;
late final Directory _downloadsDir;
late final File _statsFile;
late final File _logFile;

const _mime = <String, String>{
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.apk': 'application/vnd.android.package-archive',
  '.zip': 'application/zip',
  '.exe': 'application/vnd.microsoft.portable-executable',
};

Future<void> main() async {
  final scriptDir = File.fromUri(Platform.script).parent; // .../server
  final root = scriptDir.parent; // корень проекта
  _publicDir = Directory(
    '${root.path}${Platform.pathSeparator}site'
    '${Platform.pathSeparator}public',
  );
  _downloadsDir = Directory(
    '${_publicDir.path}${Platform.pathSeparator}downloads',
  );
  _statsFile = File(
    '${root.path}${Platform.pathSeparator}site'
    '${Platform.pathSeparator}stats.json',
  );
  _logFile = File(
    '${root.path}${Platform.pathSeparator}site'
    '${Platform.pathSeparator}downloads.log',
  );

  if (!_publicDir.existsSync()) {
    stderr.writeln('Нет папки ${_publicDir.path}');
    exitCode = 1;
    return;
  }
  _downloadsDir.createSync(recursive: true);
  await _loadStats();

  final host = Platform.environment['HOST'] ?? '0.0.0.0';
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  final server = await HttpServer.bind(host, port, shared: false);
  stdout.writeln('Listen Music landing: http://localhost:$port/');
  stdout.writeln('Статика: ${_publicDir.path}');

  await for (final request in server) {
    unawaited(_handle(request));
  }
}

Future<void> _handle(HttpRequest request) async {
  final response = request.response;
  response.headers.set('X-Content-Type-Options', 'nosniff');
  try {
    final path = request.uri.path;
    if (path == '/api/stats') {
      final stats = await _loadStats();
      await _json(response, {
        ...stats,
        'total': (stats['android'] ?? 0) + (stats['windows'] ?? 0),
        'androidBytes': _sizeOf(_androidPath),
        'windowsBytes': _sizeOf(_windowsPath),
        'version': Platform.environment['APP_VERSION'] ?? '1.0.0',
      });
      return;
    }
    if (path == '/healthz') {
      response.statusCode = HttpStatus.ok;
      response.write('ok');
      await response.close();
      return;
    }
    if (path == '/download/android' || path == '/download/windows') {
      await _download(
        request,
        path == '/download/android' ? 'android' : 'windows',
      );
      return;
    }
    if (path == '/' || path.isEmpty) {
      await _serveFile(request, File('${_publicDir.path}/index.html'));
      return;
    }
    // Статика: только внутри site/public, без выхода через ..
    final relative = Uri.decodeComponent(path)
        .replaceFirst(RegExp(r'^[/\\]+'), '');
    final target = File(
      '${_publicDir.path}${Platform.pathSeparator}'
      '${relative.replaceAll(RegExp(r'[/\\]'), Platform.pathSeparator)}',
    );
    if (!_insidePublic(target)) {
      response.statusCode = HttpStatus.forbidden;
      response.write('forbidden');
      await response.close();
      return;
    }
    if (!target.existsSync() || FileSystemEntity.isDirectorySync(target.path)) {
      response.statusCode = HttpStatus.notFound;
      response.write('not found');
      await response.close();
      return;
    }
    await _serveFile(request, target);
  } catch (error, stack) {
    stderr.writeln('request error: $error\n$stack');
    try {
      response.statusCode = HttpStatus.internalServerError;
      response.write('internal error');
      await response.close();
    } catch (_) {
      // Клиент уже отключился.
    }
  }
}

bool _insidePublic(File file) {
  final root = _publicDir.absolute.path.toLowerCase();
  final path = file.absolute.path.toLowerCase();
  return path == root || path.startsWith('$root${Platform.pathSeparator}');
}

int _sizeOf(String relative) {
  final file = File('${_publicDir.path}/$relative');
  return file.existsSync() ? file.lengthSync() : 0;
}

Future<void> _download(HttpRequest request, String platform) async {
  final response = request.response;
  final file = File(
    '${_publicDir.path}/${platform == 'android' ? _androidPath : _windowsPath}',
  );
  if (!file.existsSync()) {
    response.statusCode = HttpStatus.notFound;
    response.headers.contentType = ContentType.html;
    response.write(
      '<!doctype html><meta charset="utf-8">'
      '<body style="background:#0b0b0c;color:#eee;font-family:system-ui;'
      'padding:48px;line-height:1.6">'
      '<h1>Сборка ещё не собрана</h1>'
      '<p>Запустите <code>powershell -File tools/package.ps1</code> — '
      'скрипт соберёт APK и архив для Windows.</p></body>',
    );
    await response.close();
    return;
  }

  if (request.method != 'GET' && request.method != 'HEAD') {
    response.statusCode = HttpStatus.methodNotAllowed;
    await response.close();
    return;
  }

  if (request.method == 'GET') {
    await _bumpStat(platform);
    unawaited(_logDownload(request, platform));
  }

  final name = platform == 'android'
      ? 'ListenMusic.apk'
      : 'ListenMusic-windows.zip';
  response.headers.set(
    'Content-Type',
    _mime[platform == 'android' ? '.apk' : '.zip']!,
  );
  response.headers.set('Content-Disposition', 'attachment; filename="$name"');
  response.headers.set('Content-Length', '${file.lengthSync()}');
  response.headers.set('Cache-Control', 'no-store');
  if (request.method == 'HEAD') {
    await response.close();
    return;
  }
  await response.addStream(file.openRead());
  await response.close();
}

Future<void> _serveFile(HttpRequest request, File file) async {
  final response = request.response;
  final ext = _extension(file.path);
  response.headers.set(
    'Content-Type',
    _mime[ext] ?? 'application/octet-stream',
  );
  response.headers.set('Cache-Control', 'no-cache');
  response.headers.set('Content-Length', '${file.lengthSync()}');
  if (request.method == 'HEAD') {
    await response.close();
    return;
  }
  await response.addStream(file.openRead());
  await response.close();
}

String _extension(String path) {
  final dot = path.lastIndexOf('.');
  return dot < 0 ? '' : path.substring(dot).toLowerCase();
}

Future<void> _json(HttpResponse response, Map<String, Object?> body) async {
  response.headers.contentType = ContentType.json;
  response.headers.set('Cache-Control', 'no-store');
  response.write(jsonEncode(body));
  await response.close();
}

Future<Map<String, int>> _loadStats() async {
  if (!_statsFile.existsSync()) {
    _statsFile.parent.createSync(recursive: true);
    await _statsFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'android': 0,
        'windows': 0,
        'since': DateTime.now().toUtc().toIso8601String(),
      }),
    );
  }
  try {
    final raw = jsonDecode(await _statsFile.readAsString());
    final map = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
    return {
      'android': (map['android'] as num?)?.toInt() ?? 0,
      'windows': (map['windows'] as num?)?.toInt() ?? 0,
    };
  } catch (_) {
    return {'android': 0, 'windows': 0};
  }
}

int _bumpLock = 0;

Future<void> _bumpStat(String platform) async {
  // Всё в одном изоляте, но запросы обрабатываются конкурентно — выстраиваем
  // обновление файла в очередь, чтобы не потерять счётчик.
  while (_bumpLock != 0) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  _bumpLock = 1;
  try {
    final stats = await _loadStats();
    stats[platform] = (stats[platform] ?? 0) + 1;
    final raw = _statsFile.existsSync()
        ? jsonDecode(await _statsFile.readAsString())
        : <String, dynamic>{};
    final since = raw is Map && raw['since'] is String
        ? raw['since'] as String
        : DateTime.now().toUtc().toIso8601String();
    await _statsFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert({...stats, 'since': since}),
    );
  } finally {
    _bumpLock = 0;
  }
}

Future<void> _logDownload(HttpRequest request, String platform) async {
  final ip = request.connectionInfo?.remoteAddress.address ?? '-';
  final agent = request.headers.value(HttpHeaders.userAgentHeader) ?? '-';
  final line =
      '${DateTime.now().toUtc().toIso8601String()}\t$platform\t$ip\t$agent\n';
  try {
    await _logFile.writeAsString(line, mode: FileMode.append, flush: true);
  } catch (_) {
    // Лог не критичен.
  }
}
