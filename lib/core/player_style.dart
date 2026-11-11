import 'package:flutter/material.dart';

import 'track_palette.dart';

/// Форма обложки в полноэкранном плеере.
enum CoverShape { circle, rounded, square }

/// Откуда берётся фон плеера.
enum PlayerBackground { cover, gradient, solid }

/// Пользовательское оформление плеера: форма обложки, фон и акцент.
///
/// Хранится в `settings.json`, поэтому все поля — простые числа и строки.
@immutable
class PlayerStyle {
  const PlayerStyle({
    this.coverShape = CoverShape.circle,
    this.coverSpin = true,
    this.pulse = 1.0,
    this.accent = 0,
    this.background = PlayerBackground.cover,
    this.backgroundTop = 0xFF151A24,
    this.backgroundBottom = 0xFF05070A,
    this.reaction = 1.0,
  });

  static const PlayerStyle defaults = PlayerStyle();

  final CoverShape coverShape;
  final bool coverSpin;

  /// Сила пульсации обложки: 0 — не реагирует, 1 — как сейчас.
  final double pulse;

  /// Цвет акцента. 0 — брать из обложки.
  final int accent;

  final PlayerBackground background;
  final int backgroundTop;
  final int backgroundBottom;

  /// Сила реакции фона на музыку: 0 — статичный, 1 — обычная.
  final double reaction;

  Color? get accentColor => accent == 0 ? null : Color(accent);
  Color get topColor => Color(backgroundTop);
  Color get bottomColor => Color(backgroundBottom);

  PlayerStyle copyWith({
    CoverShape? coverShape,
    bool? coverSpin,
    double? pulse,
    int? accent,
    PlayerBackground? background,
    int? backgroundTop,
    int? backgroundBottom,
    double? reaction,
  }) {
    return PlayerStyle(
      coverShape: coverShape ?? this.coverShape,
      coverSpin: coverSpin ?? this.coverSpin,
      pulse: (pulse ?? this.pulse).clamp(0.0, 1.5),
      accent: accent ?? this.accent,
      background: background ?? this.background,
      backgroundTop: backgroundTop ?? this.backgroundTop,
      backgroundBottom: backgroundBottom ?? this.backgroundBottom,
      reaction: (reaction ?? this.reaction).clamp(0.0, 1.5),
    );
  }

  /// Накладывает акцент пользователя на палитру обложки.
  TrackPalette tint(TrackPalette palette) {
    final selected = accentColor;
    if (selected == null) return palette;
    final hsl = HSLColor.fromColor(selected);
    final tinted = hsl
        .withSaturation(hsl.saturation.clamp(0.45, 0.95))
        .withLightness(hsl.lightness.clamp(0.38, 0.62))
        .toColor();
    final alt = HSLColor.fromColor(tinted)
        .withHue((hsl.hue + 38) % 360)
        .withLightness((hsl.lightness + 0.04).clamp(0.0, 1.0))
        .toColor();
    final base = HSLColor.fromColor(tinted)
        .withSaturation((hsl.saturation * 0.55).clamp(0.2, 0.55))
        .withLightness(0.14)
        .toColor();
    final glow = HSLColor.fromColor(tinted)
        .withSaturation((hsl.saturation * 0.7).clamp(0.25, 0.7))
        .withLightness((hsl.lightness + 0.18).clamp(0.45, 0.72))
        .toColor();
    return TrackPalette(
      base: base,
      accent: tinted,
      accentAlt: alt,
      deep: palette.deep,
      glow: glow,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'coverShape': coverShape.name,
    'coverSpin': coverSpin,
    'pulse': pulse,
    'accent': accent,
    'background': background.name,
    'backgroundTop': backgroundTop,
    'backgroundBottom': backgroundBottom,
    'reaction': reaction,
  };

  static PlayerStyle fromJson(Map<String, dynamic> json) {
    T pick<T extends Enum>(List<T> values, Object? raw, T fallback) {
      if (raw is String) {
        for (final value in values) {
          if (value.name == raw) return value;
        }
      }
      return fallback;
    }

    double number(Object? raw, double fallback, double min, double max) {
      if (raw is num) return raw.toDouble().clamp(min, max);
      return fallback;
    }

    int color(Object? raw, int fallback) {
      if (raw is num) return raw.toInt();
      return fallback;
    }

    const base = PlayerStyle.defaults;
    return PlayerStyle(
      coverShape: pick(CoverShape.values, json['coverShape'], base.coverShape),
      coverSpin: json['coverSpin'] is bool
          ? json['coverSpin'] as bool
          : base.coverSpin,
      pulse: number(json['pulse'], base.pulse, 0.0, 1.5),
      accent: color(json['accent'], base.accent),
      background: pick(
        PlayerBackground.values,
        json['background'],
        base.background,
      ),
      backgroundTop: color(json['backgroundTop'], base.backgroundTop),
      backgroundBottom: color(json['backgroundBottom'], base.backgroundBottom),
      reaction: number(json['reaction'], base.reaction, 0.0, 1.5),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PlayerStyle &&
        other.coverShape == coverShape &&
        other.coverSpin == coverSpin &&
        (other.pulse - pulse).abs() < 0.001 &&
        other.accent == accent &&
        other.background == background &&
        other.backgroundTop == backgroundTop &&
        other.backgroundBottom == backgroundBottom &&
        (other.reaction - reaction).abs() < 0.001;
  }

  @override
  int get hashCode => Object.hash(
    coverShape,
    coverSpin,
    pulse,
    accent,
    background,
    backgroundTop,
    backgroundBottom,
    reaction,
  );

  /// Готовые варианты для экрана оформления.
  static const List<PlayerStyle> presets = <PlayerStyle>[
    PlayerStyle(),
    PlayerStyle(
      background: PlayerBackground.solid,
      backgroundTop: 0xFF000000,
      backgroundBottom: 0xFF000000,
      reaction: 0.55,
      pulse: 0.6,
    ),
    PlayerStyle(
      accent: 0xFF9B7BFF,
      background: PlayerBackground.gradient,
      backgroundTop: 0xFF1B1233,
      backgroundBottom: 0xFF07040F,
      pulse: 1.1,
    ),
    PlayerStyle(
      accent: 0xFFFF7A59,
      background: PlayerBackground.gradient,
      backgroundTop: 0xFF2B120C,
      backgroundBottom: 0xFF0B0504,
    ),
    PlayerStyle(
      accent: 0xFF59C8FF,
      background: PlayerBackground.gradient,
      backgroundTop: 0xFF0B1C2A,
      backgroundBottom: 0xFF04090D,
      coverShape: CoverShape.rounded,
    ),
    PlayerStyle(
      accent: 0xFFE8E8E8,
      background: PlayerBackground.solid,
      backgroundTop: 0xFF0C0C0C,
      backgroundBottom: 0xFF0C0C0C,
      pulse: 0.35,
      reaction: 0.4,
      coverShape: CoverShape.square,
      coverSpin: false,
    ),
  ];

  static String presetName(int index) {
    switch (index) {
      case 0:
        return 'Из обложки';
      case 1:
        return 'AMOLED';
      case 2:
        return 'Фиолет';
      case 3:
        return 'Закат';
      case 4:
        return 'Лёд';
      case 5:
        return 'Моно';
      default:
        return 'Свой';
    }
  }
}

/// Пресеты акцента для быстрого выбора.
const List<Color> kAccentSwatches = <Color>[
  Color(0xFF1DB954),
  Color(0xFF59C8FF),
  Color(0xFF9B7BFF),
  Color(0xFFFF7A59),
  Color(0xFFFFD166),
  Color(0xFFFF5C8A),
  Color(0xFF4DE0C0),
  Color(0xFFE8E8E8),
];

/// Пресеты фоновых пар: верх и низ градиента.
const List<(Color, Color)> kBackgroundSwatches = <(Color, Color)>[
  (Color(0xFF151A24), Color(0xFF05070A)),
  (Color(0xFF000000), Color(0xFF000000)),
  (Color(0xFF1B1233), Color(0xFF07040F)),
  (Color(0xFF2B120C), Color(0xFF0B0504)),
  (Color(0xFF0B1C2A), Color(0xFF04090D)),
  (Color(0xFF10251A), Color(0xFF040A06)),
  (Color(0xFF2A0F1A), Color(0xFF0A0406)),
];
