import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'ym_auth.dart';

class Session {
  final String token;
  final String refreshToken;
  final String login;
  final int uid;
  final int expiresAt;

  const Session({
    required this.token,
    this.refreshToken = '',
    required this.login,
    required this.uid,
    this.expiresAt = 0,
  });

  Map<String, dynamic> toJson() => {
    'token': token,
    'refreshToken': refreshToken,
    'login': login,
    'uid': uid,
    'expiresAt': expiresAt,
  };

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    final d = Directory('${dir.path}/ymusic');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}/session.json');
  }

  static Future<void> save(Session s) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(s.toJson()), flush: true);
  }

  static Future<Session?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final token = j['token'] as String?;
      if (token == null || token.isEmpty) return null;
      return Session(
        token: token,
        refreshToken: (j['refreshToken'] ?? '') as String,
        login: (j['login'] ?? '') as String,
        uid: int.tryParse('${j['uid'] ?? 0}') ?? 0,
        expiresAt: int.tryParse('${j['expiresAt'] ?? 0}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Постоянный идентификатор устройства для Device Flow.
  static Future<String> deviceId() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final d = Directory('${dir.path}/ymusic');
      if (!await d.exists()) await d.create(recursive: true);
      final f = File('${d.path}/device_id');
      if (await f.exists()) {
        final v = (await f.readAsString()).trim();
        if (v.isNotEmpty) return v;
      }
      final v = YmAuth.randomDeviceId();
      await f.writeAsString(v, flush: true);
      return v;
    } catch (_) {
      return YmAuth.randomDeviceId();
    }
  }
}
