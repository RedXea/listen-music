import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/discord_presence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('listen/discord');
  final calls = <MethodCall>[];

  setUp(() async {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    await DiscordPresence.instance.configure(enabled: false, appId: '');
    calls.clear();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('включение передаёт Application ID в нативную часть', () async {
    await DiscordPresence.instance.configure(
      enabled: true,
      appId: ' 1234567890 ',
    );
    expect(calls.single.method, 'enable');
    expect(calls.single.arguments, {'appId': '1234567890'});
  });

  test('статус содержит трек, обложку и таймкоды', () async {
    await DiscordPresence.instance.configure(
      enabled: true,
      appId: '1234567890',
    );
    calls.clear();
    DiscordPresence.instance.sync(
      title: 'Ночной город',
      artists: 'Тестовый исполнитель',
      coverUrl: 'https://example.com/cover.jpeg',
      position: const Duration(seconds: 30),
      duration: const Duration(minutes: 3),
      playing: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final update = calls.firstWhere((call) => call.method == 'update');
    final activity = jsonDecode(
      (update.arguments as Map<Object?, Object?>)['activity'] as String,
    ) as Map<String, dynamic>;
    expect(activity['details'], 'Ночной город');
    expect(activity['state'], 'Тестовый исполнитель');
    expect(activity['assets']['large_image'], 'https://example.com/cover.jpeg');
    expect(activity['timestamps']['start'], isA<int>());
    expect(activity['timestamps']['end'], isA<int>());
  });

  test('на паузе не отправляет прогресс', () async {
    await DiscordPresence.instance.configure(
      enabled: true,
      appId: '1234567890',
    );
    calls.clear();
    DiscordPresence.instance.sync(
      title: 'Track',
      artists: 'Artist',
      coverUrl: '',
      position: const Duration(seconds: 10),
      duration: const Duration(minutes: 3),
      playing: false,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final update = calls.firstWhere((call) => call.method == 'update');
    final activity = jsonDecode(
      (update.arguments as Map<Object?, Object?>)['activity'] as String,
    ) as Map<String, dynamic>;
    expect(activity.containsKey('timestamps'), isFalse);
  });

  test('длинные подписи обрезаются до лимита Discord', () async {
    await DiscordPresence.instance.configure(
      enabled: true,
      appId: '1234567890',
    );
    calls.clear();
    DiscordPresence.instance.sync(
      title: 'Очень длинное название трека ' * 12,
      artists: 'Очень длинный исполнитель ' * 12,
      coverUrl: '',
      position: Duration.zero,
      duration: const Duration(minutes: 3),
      playing: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final update = calls.firstWhere((call) => call.method == 'update');
    final activity = jsonDecode(
      (update.arguments as Map<Object?, Object?>)['activity'] as String,
    ) as Map<String, dynamic>;
    expect(
      utf8.encode(activity['details'] as String).length,
      lessThanOrEqualTo(128),
    );
    expect(
      utf8.encode(activity['state'] as String).length,
      lessThanOrEqualTo(128),
    );
  });
}
