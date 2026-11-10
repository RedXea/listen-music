import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/diag.dart';
import 'player_controller.dart';
import 'theme.dart';

Future<void> showEqualizer(BuildContext context, PlayerController controller) {
  final equalizer = controller.equalizer;
  if (equalizer == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.93,
      child: EqualizerSheet(controller: controller),
    ),
  );
}

/// Пресет эквалайзера: усиление по опорным частотам (32 Гц … 16 кГц)
/// и добавка bass boost в децибелах.
class _EqPreset {
  const _EqPreset(this.name, this.icon, this.gains, {this.boost = 0});

  final String name;
  final IconData icon;
  final List<double> gains;
  final double boost;
}

const _anchorFreqs = <double>[
  32,
  64,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

const _presets = <_EqPreset>[
  _EqPreset('Плоский', Icons.remove, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  _EqPreset('Bass Boost', Icons.speaker, [8, 7, 5, 3, 1, 0, -1, -1, 0, 0]),
  _EqPreset('Bass Boost+', Icons.graphic_eq, [
    11,
    10,
    8,
    5,
    2,
    0,
    -1,
    0,
    1,
    2,
  ], boost: 4),
  _EqPreset('Вокал', Icons.mic_none, [-2, -1, 0, 1, 3, 4, 4, 2, 1, 0]),
  _EqPreset('Рок', Icons.rocket_launch, [5, 4, 3, 1, -1, 0, 2, 3, 4, 4]),
  _EqPreset('Поп', Icons.celebration, [-1, 0, 1, 2, 3, 3, 2, 0, 0, 1]),
  _EqPreset('Электроника', Icons.bolt, [6, 5, 3, 0, -1, 1, 2, 3, 4, 3]),
  _EqPreset('Хип-хоп', Icons.album, [7, 6, 4, 2, 0, -1, 1, 2, 2, 3]),
  _EqPreset('Классика', Icons.piano, [3, 2, 1, 0, 0, 0, 0, 1, 2, 3]),
  _EqPreset('Джаз', Icons.music_note, [3, 2, 1, 0, 1, 1, 1, 2, 3, 2]),
  _EqPreset('Требл', Icons.trending_up, [-4, -3, -2, -1, 0, 2, 4, 5, 6, 6]),
  _EqPreset('Громкость', Icons.volume_up, [
    3,
    2,
    2,
    1,
    0,
    0,
    1,
    1,
    2,
    2,
  ], boost: 6),
];

double _gainFor(List<double> anchors, double hz) {
  if (hz <= _anchorFreqs.first) return anchors.first;
  if (hz >= _anchorFreqs.last) return anchors.last;
  for (var i = 0; i < _anchorFreqs.length - 1; i++) {
    final low = _anchorFreqs[i];
    final high = _anchorFreqs[i + 1];
    if (hz >= low && hz <= high) {
      final t = (math.log(hz / low) / math.log(high / low)).clamp(0.0, 1.0);
      return anchors[i] + (anchors[i + 1] - anchors[i]) * t;
    }
  }
  return 0;
}

String _hzLabel(double hz) {
  if (hz >= 1000) {
    final k = hz / 1000;
    return '${k.toStringAsFixed(k % 1 == 0 ? 0 : 1)} кГц';
  }
  return '${hz.round()} Гц';
}

class EqualizerSheet extends StatefulWidget {
  const EqualizerSheet({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<EqualizerSheet> {
  AndroidEqualizer get _eq => widget.controller.equalizer!;

  late bool _enabled = _eq.enabled;
  AndroidEqualizerParameters? _params;
  int _preset = -1;
  double _boost = 0;
  bool _boostAvailable = true;

  @override
  void initState() {
    super.initState();
    final loudness = widget.controller.loudnessEnhancer;
    if (loudness != null) {
      _boost = loudness.targetGain.clamp(0.0, 12.0);
    }
    _eq.parameters
        .then((p) {
          if (!mounted) return;
          setState(() {
            _params = p;
            _preset = _matchPreset(p);
          });
        })
        .catchError((Object _) {
          // Эффект ещё не активирован — параметры придут после старта трека.
        });
  }

  int _matchPreset(AndroidEqualizerParameters params) {
    for (var i = 0; i < _presets.length; i++) {
      final anchors = _presets[i].gains;
      var matches = true;
      for (final band in params.bands) {
        final target = _gainFor(anchors, band.centerFrequency);
        if ((band.gain - target).abs() > 0.7) {
          matches = false;
          break;
        }
      }
      if (matches && (_presets[i].boost - _boost).abs() < 0.7) return i;
    }
    return -1;
  }

  Future<void> _applyPreset(int index) async {
    final preset = _presets[index];
    setState(() => _preset = index);
    if (!_enabled) {
      setState(() => _enabled = true);
      try {
        await _eq.setEnabled(true);
      } catch (e) {
        await diagLog('EQ_ENABLE_ERROR $e');
      }
    }
    final params = _params;
    if (params != null) {
      for (final band in params.bands) {
        final gain = _gainFor(
          preset.gains,
          band.centerFrequency,
        ).clamp(params.minDecibels, params.maxDecibels);
        try {
          await band.setGain(gain);
        } catch (e) {
          await diagLog('EQ_BAND_ERROR $e');
        }
      }
    }
    await _setBoost(preset.boost);
    if (mounted) setState(() => _preset = index);
  }

  Future<void> _setBoost(double value) async {
    final next = value.clamp(0.0, 12.0);
    setState(() => _boost = next);
    final loudness = widget.controller.loudnessEnhancer;
    if (loudness == null) return;
    try {
      if (next > 0.05) {
        await loudness.setEnabled(true);
        await loudness.setTargetGain(next);
      } else {
        await loudness.setEnabled(false);
        await loudness.setTargetGain(0);
      }
    } catch (e) {
      await diagLog('EQ_BOOST_ERROR $e');
      if (mounted) setState(() => _boostAvailable = false);
    }
  }

  Future<void> _reset() async {
    final params = _params;
    if (params != null) {
      for (final band in params.bands) {
        try {
          await band.setGain(0);
        } catch (e) {
          await diagLog('EQ_BAND_ERROR $e');
        }
      }
    }
    await _setBoost(0);
    if (mounted) {
      setState(() {
        _preset = 0;
        _params = params;
      });
    }
  }

  void _onBandManualChange() {
    if (_preset != -1) {
      setState(() => _preset = -1);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final params = _params;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
          child: Row(
            children: [
              const Text(
                'Эквалайзер',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.4,
                ),
              ),
              const Spacer(),
              Switch(
                value: _enabled,
                activeThumbColor: SpColor.green,
                activeTrackColor: SpColor.green.withValues(alpha: 0.4),
                inactiveThumbColor: SpColor.textMuted,
                inactiveTrackColor: SpColor.cardHover,
                onChanged: (v) async {
                  setState(() => _enabled = v);
                  try {
                    await _eq.setEnabled(v);
                  } catch (e) {
                    await diagLog('EQ_ENABLE_ERROR $e');
                  }
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: SpColor.divider),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Профили',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: params == null ? null : _reset,
                    style: TextButton.styleFrom(
                      foregroundColor: SpColor.textSecondary,
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    icon: const Icon(Icons.restart_alt, size: 17),
                    label: const Text('Сброс'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _presets.length; i++)
                    _PresetChip(
                      preset: _presets[i],
                      selected: _preset == i,
                      enabled: params != null,
                      onTap: () => _applyPreset(i),
                    ),
                ],
              ),
              if (params != null) ...[
                const SizedBox(height: 18),
                _EqCurve(params: params, height: 96),
              ],
              const SizedBox(height: 22),
              const Text(
                'Полосы частот',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              const Text(
                'Двигайте ползунки — звук меняется сразу.',
                style: TextStyle(fontSize: 12, color: SpColor.textSecondary),
              ),
              const SizedBox(height: 10),
              if (params == null)
                const _EqHint()
              else
                for (final band in params.bands)
                  _BandTile(
                    band: band,
                    params: params,
                    enabled: _enabled,
                    onChanged: _onBandManualChange,
                  ),
              const SizedBox(height: 22),
              _BassBoostCard(
                value: _boost,
                available: _boostAvailable,
                onChanged: _setBoost,
              ),
              const SizedBox(height: 14),
              const Text(
                'Эффекты применяются к текущему воспроизведению. '
                'Bass boost добавляет низкие частоты и общую громкость.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: SpColor.textMuted,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final _EqPreset preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.black : SpColor.text;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? SpColor.green : SpColor.cardHover,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? SpColor.green
                  : Colors.white.withValues(alpha: 0.06),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                preset.icon,
                size: 15,
                color: selected
                    ? Colors.black
                    : enabled
                    ? SpColor.textSecondary
                    : SpColor.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                preset.name,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: enabled ? fg : SpColor.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EqHint extends StatelessWidget {
  const _EqHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SpColor.card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Icons.equalizer, color: SpColor.textMuted, size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Полосы станут активны после начала воспроизведения.',
              style: TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _BandTile extends StatelessWidget {
  const _BandTile({
    required this.band,
    required this.params,
    required this.enabled,
    required this.onChanged,
  });

  final AndroidEqualizerBand band;
  final AndroidEqualizerParameters params;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: band.gainStream,
      initialData: band.gain,
      builder: (context, snap) {
        final raw = snap.data ?? 0;
        final gain = raw
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                child: Text(
                  _hzLabel(band.centerFrequency),
                  style: const TextStyle(
                    fontSize: 12,
                    color: SpColor.textSecondary,
                  ),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: spSliderTheme(
                    active: SpColor.green,
                    trackHeight: 3,
                    thumbRadius: 5,
                  ),
                  child: Slider(
                    min: params.minDecibels,
                    max: params.maxDecibels,
                    value: gain,
                    onChanged: enabled
                        ? (v) {
                            band.setGain(v);
                            onChanged();
                          }
                        : null,
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 140),
                  style: TextStyle(
                    fontSize: 11,
                    color: gain.abs() < 0.05
                        ? SpColor.textMuted
                        : SpColor.green,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: Text(
                    '${gain > 0 ? '+' : ''}${gain.toStringAsFixed(1)} дБ',
                    textAlign: TextAlign.right,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BassBoostCard extends StatelessWidget {
  const _BassBoostCard({
    required this.value,
    required this.available,
    required this.onChanged,
  });

  final double value;
  final bool available;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = value > 0.05;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? [const Color(0xFF163B26), const Color(0xFF14251B)]
              : [SpColor.cardHover, SpColor.card],
        ),
        border: Border.all(
          color: active
              ? SpColor.green.withValues(alpha: 0.45)
              : SpColor.divider,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: active
                      ? SpColor.green.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.05),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.surround_sound_rounded,
                  size: 20,
                  color: active ? SpColor.green : SpColor.textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bass Boost',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !available
                          ? 'Недоступно на этом устройстве'
                          : active
                          ? 'Низкие частоты и общая громкость'
                          : 'Усиление низких частот выключено',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: Text(
                  '+${value.toStringAsFixed(1)} дБ',
                  key: ValueKey(value.round()),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: active ? SpColor.green : SpColor.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: spSliderTheme(
              active: SpColor.green,
              trackHeight: 3,
              thumbRadius: 6,
            ),
            child: Slider(
              value: value.clamp(0.0, 12.0),
              max: 12,
              divisions: 24,
              onChanged: available ? onChanged : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Кривая АЧХ по текущим усилениям полос.
class _EqCurve extends StatelessWidget {
  const _EqCurve({required this.params, required this.height});

  final AndroidEqualizerParameters params;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: height,
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1C1C1C), Color(0xFF121212)],
          ),
        ),
        child: CustomPaint(
          painter: _EqCurvePainter(params),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  _EqCurvePainter(this.params);

  final AndroidEqualizerParameters params;

  @override
  void paint(Canvas canvas, Size size) {
    if (params.bands.isEmpty) return;
    final minGain = params.minDecibels;
    final maxGain = params.maxDecibels;
    final minHz = params.bands.first.centerFrequency;
    final maxHz = params.bands.last.centerFrequency;

    double xFor(double hz) {
      if (maxHz <= minHz) return size.width / 2;
      return (math.log(hz / minHz) / math.log(maxHz / minHz)) * size.width;
    }

    double yFor(double gain) {
      final t = (gain - minGain) / (maxGain - minGain);
      return size.height - t.clamp(0.0, 1.0) * size.height;
    }

    // Сетка и нулевая линия.
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (final f in const [0.25, 0.5, 0.75]) {
      final x = size.width * f;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    final zeroY = yFor(0);
    canvas.drawLine(
      Offset(0, zeroY),
      Offset(size.width, zeroY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 1,
    );

    final points = <Offset>[
      for (final band in params.bands)
        Offset(
          xFor(band.centerFrequency),
          yFor(band.gain.clamp(minGain, maxGain).toDouble()),
        ),
    ];

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final cur = points[i];
      final mid = Offset((prev.dx + cur.dx) / 2, (prev.dy + cur.dy) / 2);
      line.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    }
    line.lineTo(points.last.dx, points.last.dy);

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x331DB954), Color(0x001DB954)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = SpColor.green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (final point in points) {
      canvas.drawCircle(point, 3.2, Paint()..color = SpColor.green);
      canvas.drawCircle(
        point,
        6.5,
        Paint()..color = SpColor.green.withValues(alpha: 0.18),
      );
    }
  }

  @override
  bool shouldRepaint(_EqCurvePainter oldDelegate) => true;
}
