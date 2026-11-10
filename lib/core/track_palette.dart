import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'diag.dart';

/// Цветовая схема фона, подобранная под обложку конкретного трека.
///
/// Фон плеера больше не «фирменно-зелёный» для всех песен: у каждой обложки
/// берётся доминирующий оттенок, который приводится к тёмному, спокойному
/// виду. Поэтому градиент меняется вместе с треком, а вспышки на бит остаются
/// мягкими и не «моргают» белым.
@immutable
class TrackPalette {
  const TrackPalette({
    required this.base,
    required this.accent,
    required this.accentAlt,
    required this.deep,
    required this.glow,
  });

  /// Верхний, самый светлый тон градиента.
  final Color base;

  /// Насыщенный акцент: пятна света и подсветка обложки.
  final Color accent;

  /// Второй оттенок обложки: с ним градиент переливается, а не остаётся
  /// однотонным. Для монохромных картинок подбирается соседний/контрастный.
  final Color accentAlt;

  /// Почти чёрный низ панели.
  final Color deep;

  /// Светлый блик для тонких линий и ореола.
  final Color glow;

  /// Спокойная зелёная схема, если обложку получить не удалось.
  static const TrackPalette fallback = TrackPalette(
    base: Color(0xFF193126),
    accent: Color(0xFF2E734A),
    accentAlt: Color(0xFF2F5B78),
    deep: Color(0xFF070A08),
    glow: Color(0xFF74C795),
  );

  static const int _maxCache = 64;
  static final Map<String, TrackPalette> _cache = <String, TrackPalette>{};
  static final Map<String, Future<TrackPalette?>> _pending =
      <String, Future<TrackPalette?>>{};

  /// Уже посчитанная схема (чтобы не мигать фоном при открытии плеера).
  static TrackPalette? cached(String url) {
    if (url.isEmpty) return fallback;
    return _cache[url];
  }

  /// Считает схему по обложке. Повторные вызовы переиспользуют результат.
  static Future<TrackPalette?> of(String url) {
    if (url.isEmpty) return Future<TrackPalette?>.value(fallback);
    final hit = _cache[url];
    if (hit != null) return Future<TrackPalette?>.value(hit);
    return _pending.putIfAbsent(
      url,
      () => _extract(url).whenComplete(() {
        _pending.remove(url);
      }),
    );
  }

  static Future<TrackPalette?> _extract(String url) async {
    final completer = Completer<void>();
    final stream = NetworkImage(url).resolve(const ImageConfiguration());
    late final ImageStreamListener listener;

    void finish() {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    }

    listener = ImageStreamListener((info, _) async {
      try {
        final palette = await _fromImage(info.image);
        if (palette != null) {
          if (_cache.length >= _maxCache) _cache.clear();
          _cache[url] = palette;
          await diagLog(
            'PALETTE base=${_hex(palette.base)} '
            'accent=${_hex(palette.accent)} '
            'alt=${_hex(palette.accentAlt)}',
          );
        }
      } catch (_) {
        // Битая картинка — останется схема по умолчанию.
      } finally {
        finish();
      }
    }, onError: (_, _) => finish());
    stream.addListener(listener);
    await completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {},
    );
    return _cache[url];
  }

  static Future<TrackPalette?> _fromImage(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final bytes = data.buffer.asUint8List();
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return null;

    final step = math.max(1, (math.min(width, height) / 52).round());

    const buckets = 24;
    final hueWeight = List<double>.filled(buckets, 0);
    final hueCos = List<double>.filled(buckets, 0);
    final hueSin = List<double>.filled(buckets, 0);
    final hueSat = List<double>.filled(buckets, 0);
    final hueVal = List<double>.filled(buckets, 0);
    var count = 0;
    var seed = 7;

    for (var y = 0; y < height; y += step) {
      for (var x = 0; x < width; x += step) {
        final i = (y * width + x) * 4;
        if (i + 3 >= bytes.length) continue;
        final a = bytes[i + 3];
        if (a < 200) continue;
        final r = bytes[i] / 255.0;
        final g = bytes[i + 1] / 255.0;
        final b = bytes[i + 2] / 255.0;
        seed =
            (seed * 33 + bytes[i] + bytes[i + 1] * 3 + bytes[i + 2] * 7) &
            0x7FFFFFFF;
        final hsv = _hsv(r, g, b);
        final v = hsv[2];
        final s = hsv[1];
        // Белые блики и чёрные провалы не задают настроение обложки.
        if (v < 0.10 || (v > 0.96 && s < 0.10)) continue;
        count++;
        // Насыщенные участки важнее серого фона: именно они запоминаются.
        final weight = s * s * 1.9 + s * 0.6 + v * 0.12;
        final idx = (hsv[0] * buckets).floor() % buckets;
        hueWeight[idx] += weight;
        final angle = hsv[0] * math.pi * 2;
        hueCos[idx] += math.cos(angle) * weight;
        hueSin[idx] += math.sin(angle) * weight;
        hueSat[idx] += s * weight;
        hueVal[idx] += v * weight;
      }
    }

    if (count == 0) return null;

    var best = 0;
    for (var i = 1; i < buckets; i++) {
      if (hueWeight[i] > hueWeight[best]) best = i;
    }
    final total = hueWeight[best];

    double hue;
    double sat;
    double val;
    if (total < 0.2) {
      // Почти монохромная обложка: всё равно даём ей собственный оттенок,
      // стабильный для этой картинки.
      hue = (seed % 360) / 360.0;
      sat = 0.34;
      val = 0.35;
    } else {
      hue = math.atan2(hueSin[best], hueCos[best]) / (math.pi * 2);
      if (hue < 0) hue += 1.0;
      sat = (hueSat[best] / total).clamp(0.0, 1.0);
      val = (hueVal[best] / total).clamp(0.0, 1.0);
    }

    // Второй оттенок: самый заметный участок обложки, достаточно далёкий
    // по кругу от основного. Если такого нет — берём комплементарный,
    // чтобы у каждой обложки всё равно был свой перелив.
    var altHue = (hue + 0.5) % 1.0;
    var altSat = sat;
    var altVal = val;
    if (total >= 0.2) {
      var altBest = -1;
      var altScore = 0.0;
      for (var i = 0; i < buckets; i++) {
        if (i == best || hueWeight[i] <= 0) continue;
        final h = math.atan2(hueSin[i], hueCos[i]) / (math.pi * 2);
        final hh = h < 0 ? h + 1.0 : h;
        final dist = _hueDelta(hh, hue);
        if (dist < 0.14) continue;
        final score = hueWeight[i] * (0.35 + dist * 1.6);
        if (score > altScore) {
          altScore = score;
          altBest = i;
          altHue = hh;
        }
      }
      if (altBest >= 0) {
        final w = hueWeight[altBest];
        altSat = (hueSat[altBest] / w).clamp(0.0, 1.0);
        altVal = (hueVal[altBest] / w).clamp(0.0, 1.0);
      }
    }

    // Если второго выраженного оттенка нет (или он почти совпал с основным),
    // уводим его в комплементарный: перелив должен быть заметен, а не
    // превращаться в два оттенка одного и того же красного.
    if (_hueDelta(altHue, hue) < 0.18) {
      altHue = (hue + 0.5) % 1.0;
      altSat = (sat * 0.9 + 0.16).clamp(0.34, 0.78);
      altVal = (val * 0.6 + 0.22).clamp(0.24, 0.52);
    }

    final accent = HSLColor.fromAHSL(
      1,
      hue * 360,
      (sat * 0.85 + 0.12).clamp(0.30, 0.74),
      (val * 0.42 + 0.24).clamp(0.28, 0.46),
    );
    final accentAlt = HSLColor.fromAHSL(
      1,
      altHue * 360,
      (altSat * 0.82 + 0.16).clamp(0.34, 0.78),
      (altVal * 0.40 + 0.26).clamp(0.30, 0.48),
    );
    final base = HSLColor.fromAHSL(
      1,
      hue * 360,
      (sat * 0.62 + 0.10).clamp(0.22, 0.58),
      (0.13 + val * 0.05).clamp(0.11, 0.17),
    );
    final deep = HSLColor.fromAHSL(
      1,
      hue * 360,
      (sat * 0.45 + 0.08).clamp(0.16, 0.46),
      0.045,
    );
    final glow = HSLColor.fromAHSL(
      1,
      hue * 360,
      (sat * 0.55 + 0.10).clamp(0.20, 0.55),
      (accent.lightness + 0.22).clamp(0.46, 0.64),
    );

    return TrackPalette(
      base: base.toColor(),
      accent: accent.toColor(),
      accentAlt: accentAlt.toColor(),
      deep: deep.toColor(),
      glow: glow.toColor(),
    );
  }

  static double _hueDelta(double a, double b) {
    final raw = (a - b).abs() % 1.0;
    return raw > 0.5 ? 1.0 - raw : raw;
  }

  static String _hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

  static List<double> _hsv(double r, double g, double b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final d = maxC - minC;
    double h;
    if (d == 0) {
      h = 0;
    } else if (maxC == r) {
      h = ((g - b) / d) % 6;
    } else if (maxC == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h /= 6;
    if (h < 0) h += 1;
    final s = maxC == 0 ? 0.0 : d / maxC;
    return [h, s, maxC];
  }
}
