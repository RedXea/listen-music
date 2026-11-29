import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/app_settings.dart';
import 'package:yandex_music_player/core/models.dart';
import 'package:yandex_music_player/core/player_style.dart';
import 'package:yandex_music_player/core/wave_filters.dart';

YmTrack _track(
  String title, {
  int durationMs = 180000,
  String artists = 'Artist',
}) => YmTrack(
  id: title.hashCode,
  albumId: 1,
  title: title,
  artists: artists,
  durationMs: durationMs,
);

void main() {
  group('AppSettings', () {
    late Directory dir;
    late File file;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('listen_settings_');
      file = File('${dir.path}/ymusic/settings.json');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('по умолчанию громкость 100% и фильтры выключены', () async {
      final settings = await AppSettings.load(file: file);
      expect(settings, isNotNull);
      expect(settings!.volume, 1.0);
      expect(settings.waveFilters.isDefault, isTrue);
    });

    test('громкость и фильтры переживают перезагрузку', () async {
      final settings = await AppSettings.load(file: file);
      settings!.setVolume(0.37);
      settings.setWaveFilters(
        const WaveFilters(language: WaveLanguage.russian, skipRemixes: true),
      );
      await settings.flush();

      final restored = await AppSettings.load(file: file);
      expect(restored!.volume, closeTo(0.37, 0.0001));
      expect(restored.waveFilters.language, WaveLanguage.russian);
      expect(restored.waveFilters.skipRemixes, isTrue);
      expect(restored.waveFilters.skipShort, isFalse);
    });

    test('битый файл не роняет загрузку', () async {
      await file.parent.create(recursive: true);
      await file.writeAsString('{невнятный json');
      final settings = await AppSettings.load(file: file);
      expect(settings, isNotNull);
      expect(settings!.volume, 1.0);
    });

    test('оформление плеера переживает перезагрузку', () async {
      final settings = await AppSettings.load(file: file);
      const style = PlayerStyle(
        coverShape: CoverShape.rounded,
        coverSpin: false,
        pulse: 0.4,
        accent: 0xFF59C8FF,
        background: PlayerBackground.gradient,
        backgroundTop: 0xFF0B1C2A,
        backgroundBottom: 0xFF04090D,
        reaction: 0.8,
      );
      settings!.setPlayerStyle(style);
      await settings.flush();

      final restored = await AppSettings.load(file: file);
      expect(restored!.playerStyle, style);
      expect(restored.playerStyle.coverShape, CoverShape.rounded);
      expect(restored.playerStyle.coverSpin, isFalse);
      expect(restored.playerStyle.accent, 0xFF59C8FF);
    });

    test('настройки Discord переживают перезагрузку', () async {
      final settings = await AppSettings.load(file: file);
      settings!.setDiscord(enabled: true, appId: ' 1234567890 ');
      await settings.flush();

      final restored = await AppSettings.load(file: file);
      expect(restored!.discordEnabled, isTrue);
      expect(restored.discordAppId, '1234567890');
    });

    test('свои обложки плейлистов переживают перезагрузку', () async {
      final settings = await AppSettings.load(file: file);
      settings!.setPlaylistCover(42, 1001, 'file:/covers/42_1001.jpg');
      settings.setPlaylistCover(42, 1002, 'ym:covers/%%');
      await settings.flush();

      final restored = await AppSettings.load(file: file);
      expect(restored!.playlistCover(42, 1001), 'file:/covers/42_1001.jpg');
      expect(restored.playlistCover(42, 1002), 'ym:covers/%%');
      expect(restored.playlistCover(43, 1001), isNull);

      restored.setPlaylistCover(42, 1001, null);
      await restored.flush();
      final cleared = await AppSettings.load(file: file);
      expect(cleared!.playlistCover(42, 1001), isNull);
      expect(cleared.playlistCover(42, 1002), 'ym:covers/%%');
    });
  });

  group('WaveFilters', () {
    test('русские треки по кириллице', () {
      const filters = WaveFilters(language: WaveLanguage.russian);
      expect(filters.accepts(_track('Ночной город')), isTrue);
      expect(filters.accepts(_track('Night City')), isFalse);
    });

    test('иностранные треки без кириллицы', () {
      const filters = WaveFilters(language: WaveLanguage.foreign);
      expect(filters.accepts(_track('Night City')), isTrue);
      expect(filters.accepts(_track('Ночной город')), isFalse);
    });

    test('без ремиксов и ускоренных версий', () {
      const filters = WaveFilters(skipRemixes: true);
      expect(filters.accepts(_track('Song (Remix)')), isFalse);
      expect(filters.accepts(_track('Song (Slowed)')), isFalse);
      expect(filters.accepts(_track('Song')), isTrue);
    });

    test('короткие и длинные треки', () {
      const filters = WaveFilters(skipShort: true, skipLong: true);
      expect(filters.accepts(_track('Скит', durationMs: 30000)), isFalse);
      expect(
        filters.accepts(_track('Сет', durationMs: 11 * 60 * 1000)),
        isFalse,
      );
      expect(filters.accepts(_track('Песня', durationMs: 210000)), isTrue);
    });

    test('summary описывает выбранные правила', () {
      const filters = WaveFilters(
        language: WaveLanguage.russian,
        skipLong: true,
      );
      expect(filters.summary, 'русские · без длинных');
    });

    test('язык передаётся сидом Rotor', () {
      expect(const WaveFilters().rotorSeeds, isEmpty);
      expect(const WaveFilters(language: WaveLanguage.russian).rotorSeeds, [
        'settingLanguage:russian',
      ]);
      expect(const WaveFilters(language: WaveLanguage.foreign).rotorSeeds, [
        'settingLanguage:not-russian',
      ]);
    });
  });
}
