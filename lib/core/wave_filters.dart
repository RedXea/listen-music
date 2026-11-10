import 'models.dart';

/// Язык треков в «Моём потоке».
enum WaveLanguage { any, russian, foreign }

extension WaveLanguageLabel on WaveLanguage {
  String get label => switch (this) {
    WaveLanguage.any => 'Любой',
    WaveLanguage.russian => 'Русские',
    WaveLanguage.foreign => 'Иностранные',
  };
}

/// Настройки того, какие треки попадают в «Мой поток».
///
/// Фильтры применяются на клиенте: сервер отдаёт партию, а плеер оставляет
/// только подходящие треки и при необходимости запрашивает следующую партию.
class WaveFilters {
  const WaveFilters({
    this.language = WaveLanguage.any,
    this.skipRemixes = false,
    this.skipShort = false,
    this.skipLong = false,
  });

  final WaveLanguage language;

  /// Без ремиксов, мэшапов, замедленных и ускоренных версий.
  final bool skipRemixes;

  /// Без треков короче минуты (интро, скиты).
  final bool skipShort;

  /// Без треков длиннее десяти минут (лонгмиксы, сеты).
  final bool skipLong;

  static final RegExp _cyrillic = RegExp(r'[А-Яа-яЁё]');
  static final RegExp _remix = RegExp(
    r'remix|ремикс|mashup|slowed|sped\s*up|nightcore',
    caseSensitive: false,
  );

  bool get isDefault =>
      language == WaveLanguage.any && !skipRemixes && !skipShort && !skipLong;

  /// Сиды Rotor: сервер сам подбирает треки на нужном языке.
  ///
  /// `settingLanguage` — официальный сид настроек «Моей волны»
  /// (`/rotor/station/user:onyourwave/info` → `restrictions.language`).
  List<String> get rotorSeeds => switch (language) {
    WaveLanguage.any => const [],
    WaveLanguage.russian => const ['settingLanguage:russian'],
    WaveLanguage.foreign => const ['settingLanguage:not-russian'],
  };

  /// Короткое описание для кнопки «Настроить».
  String get summary {
    final parts = <String>[
      if (language != WaveLanguage.any) language.label.toLowerCase(),
      if (skipRemixes) 'без ремиксов',
      if (skipShort) 'без коротких',
      if (skipLong) 'без длинных',
    ];
    return parts.isEmpty ? 'все треки' : parts.join(' · ');
  }

  bool accepts(YmTrack track) {
    if (language != WaveLanguage.any) {
      final hasCyrillic = _cyrillic.hasMatch('${track.title} ${track.artists}');
      if (language == WaveLanguage.russian && !hasCyrillic) return false;
      if (language == WaveLanguage.foreign && hasCyrillic) return false;
    }
    if (skipRemixes && _remix.hasMatch(track.title)) return false;
    final ms = track.durationMs;
    if (skipShort && ms > 0 && ms < 60 * 1000) return false;
    if (skipLong && ms > 10 * 60 * 1000) return false;
    return true;
  }

  WaveFilters copyWith({
    WaveLanguage? language,
    bool? skipRemixes,
    bool? skipShort,
    bool? skipLong,
  }) {
    return WaveFilters(
      language: language ?? this.language,
      skipRemixes: skipRemixes ?? this.skipRemixes,
      skipShort: skipShort ?? this.skipShort,
      skipLong: skipLong ?? this.skipLong,
    );
  }

  Map<String, dynamic> toJson() => {
    'language': language.name,
    'skipRemixes': skipRemixes,
    'skipShort': skipShort,
    'skipLong': skipLong,
  };

  factory WaveFilters.fromJson(Map<String, dynamic> json) {
    return WaveFilters(
      language: WaveLanguage.values.firstWhere(
        (value) => value.name == json['language'],
        orElse: () => WaveLanguage.any,
      ),
      skipRemixes: json['skipRemixes'] == true,
      skipShort: json['skipShort'] == true,
      skipLong: json['skipLong'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WaveFilters &&
      other.language == language &&
      other.skipRemixes == skipRemixes &&
      other.skipShort == skipShort &&
      other.skipLong == skipLong;

  @override
  int get hashCode => Object.hash(language, skipRemixes, skipShort, skipLong);
}
