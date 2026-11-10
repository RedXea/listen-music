import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'diag.dart';

class DeviceCode {
  final String deviceCode;
  final String userCode;
  final String verificationUrl;
  final int interval;
  final int expiresIn;

  const DeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.interval,
    required this.expiresIn,
  });
}

class YmToken {
  final String accessToken;
  final String refreshToken;
  final int expiresIn;

  const YmToken({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
  });
}

class YmAuthException implements Exception {
  final String message;
  YmAuthException(this.message);
  @override
  String toString() => message;
}

class YmAuth {
  static const String clientId = '23cabbbdc6cd418abb4b39c32c41195d';
  static const String clientSecret = '53bc75238f0c4d08a118e51fe9203300';
  static const String _base = 'https://oauth.yandex.ru';

  static String randomDeviceId() {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final r = Random.secure();
    return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// Запрашивает код для входа через Device Flow.
  static Future<DeviceCode> requestCode(String deviceId) async {
    final resp = await http
        .post(
          Uri.parse('$_base/device/code'),
          body: {
            'client_id': clientId,
            'device_id': deviceId,
            'device_name': 'Yandex Music Player',
          },
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw YmAuthException('Не удалось получить код (${resp.statusCode})');
    }
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    return DeviceCode(
      deviceCode: '${j['device_code']}',
      userCode: '${j['user_code']}',
      verificationUrl: '${j['verification_url'] ?? 'https://ya.ru/device'}',
      interval: int.tryParse('${j['interval'] ?? 5}') ?? 5,
      expiresIn: int.tryParse('${j['expires_in'] ?? 300}') ?? 300,
    );
  }

  /// Один шаг опроса. null — пользователь ещё не подтвердил.
  static Future<YmToken?> poll(DeviceCode code) async {
    final resp = await http
        .post(
          Uri.parse('$_base/token'),
          body: {
            'grant_type': 'device_code',
            'code': code.deviceCode,
            'client_id': clientId,
            'client_secret': clientSecret,
          },
        )
        .timeout(const Duration(seconds: 30));

    final body = utf8.decode(resp.bodyBytes);
    if (resp.statusCode == 200) {
      final j = jsonDecode(body) as Map<String, dynamic>;
      return YmToken(
        accessToken: '${j['access_token']}',
        refreshToken: '${j['refresh_token'] ?? ''}',
        expiresIn: int.tryParse('${j['expires_in'] ?? 0}') ?? 0,
      );
    }

    String? err;
    try {
      err = (jsonDecode(body) as Map<String, dynamic>)['error']?.toString();
    } catch (_) {}
    if (err == 'authorization_pending' || err == 'slow_down') return null;
    await diagLog('AUTH_ERROR ${resp.statusCode} $err $body');
    if (err == 'expired_token') {
      throw YmAuthException('Код истёк. Получите новый.');
    }
    if (err == 'access_denied') {
      throw YmAuthException('Вход отклонён.');
    }
    throw YmAuthException('Ошибка авторизации: ${err ?? resp.statusCode}');
  }

  /// Обновление токена по refresh_token.
  static Future<YmToken?> refresh(String refreshToken) async {
    if (refreshToken.isEmpty) return null;
    final resp = await http
        .post(
          Uri.parse('$_base/token'),
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': refreshToken,
            'client_id': clientId,
            'client_secret': clientSecret,
          },
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    return YmToken(
      accessToken: '${j['access_token']}',
      refreshToken: '${j['refresh_token'] ?? refreshToken}',
      expiresIn: int.tryParse('${j['expires_in'] ?? 0}') ?? 0,
    );
  }
}
