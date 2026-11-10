import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/genres.dart';
import '../core/listening_stats.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'widgets/track_tile.dart';

enum _StatsPeriod {
  week('7 дней', Duration(days: 7)),
  month('30 дней', Duration(days: 30)),
  all('Всё время', null);

  const _StatsPeriod(this.label, this.window);

  final String label;
  final Duration? window;

  String get caption => switch (this) {
    _StatsPeriod.week => 'за последние 7 дней',
    _StatsPeriod.month => 'за последние 30 дней',
    _StatsPeriod.all => 'за всё время',
  };
}

/// Анализ прослушиваний: жанры, исполнители, треки и время.
class StatsScreen extends StatefulWidget {
  const StatsScreen({
    super.key,
    required this.api,
    required this.player,
    required this.account,
  });

  final YmApi api;
  final PlayerController player;
  final YmAccount account;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  _StatsPeriod _period = _StatsPeriod.month;
  late Future<List<YmTrack>> _likedFuture = _loadLiked();

  @override
  void initState() {
    super.initState();
    widget.player.stats.addListener(_onStatsChanged);
    widget.player.stats.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.player.stats.removeListener(_onStatsChanged);
    super.dispose();
  }

  void _onStatsChanged() {
    if (mounted) setState(() {});
  }

  Future<List<YmTrack>> _loadLiked() async {
    try {
      return await widget.api.likedTracks(widget.account.uid);
    } catch (e) {
      await diagLog('STATS_LIKES_ERROR $e');
      return const <YmTrack>[];
    }
  }

  Future<void> _refresh() async {
    setState(() => _likedFuture = _loadLiked());
    await widget.player.stats.ensureLoaded();
    if (mounted) setState(() {});
    await _likedFuture;
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: SpColor.cardHover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Очистить статистику?'),
        content: const Text(
          'Собранные прослушивания будут удалены. Это действие нельзя отменить.',
          style: TextStyle(color: SpColor.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(foregroundColor: SpColor.textSecondary),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF8A8A),
            ),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.player.stats.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Статистика очищена')));
  }

  void _playTop(List<TrackStat> tracks, int index) {
    if (index < 0 || index >= tracks.length) return;
    final queue = tracks.map((stat) => stat.event.toTrack()).toList();
    unawaited(widget.player.playQueue(queue, index));
    final err = widget.player.error;
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.player.stats.summary(window: _period.window);
    final seed = spSeedColor(widget.account.login);
    return Scaffold(
      backgroundColor: SpColor.bgDeep,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    seed.withValues(alpha: 0.45),
                    SpColor.bg,
                    SpColor.bgDeep,
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: _refresh,
              color: SpColor.green,
              backgroundColor: SpColor.cardHover,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                children: [
                  _topBar(),
                  const SizedBox(height: 10),
                  _intro(),
                  const SizedBox(height: 18),
                  _periodChips(),
                  const SizedBox(height: 20),
                  if (summary.isEmpty)
                    _emptyStats()
                  else ...[
                    _hero(summary),
                    const SizedBox(height: 24),
                    _genresSection(summary),
                    const SizedBox(height: 26),
                    _artistsSection(summary),
                    const SizedBox(height: 26),
                    _tracksSection(summary),
                    const SizedBox(height: 26),
                    _hoursSection(summary),
                  ],
                  const SizedBox(height: 20),
                  const Center(
                    child: Text(
                      'Данные хранятся только на этом устройстве',
                      style: TextStyle(fontSize: 11, color: SpColor.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: [
        SpIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Назад',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const Spacer(),
        const Text(
          'СТАТИСТИКА',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
            color: SpColor.textSecondary,
          ),
        ),
        const Spacer(),
        SpIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Очистить статистику',
          iconSize: 21,
          onPressed: _confirmClear,
        ),
      ],
    );
  }

  Widget _intro() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Что вы слушаете',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.9,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Жанры и исполнители, которые звучат у вас чаще всего ${_period.caption}.',
          style: const TextStyle(
            fontSize: 12.5,
            color: SpColor.textSecondary,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  Widget _periodChips() {
    return Row(
      children: [
        for (final period in _StatsPeriod.values) ...[
          if (period != _StatsPeriod.values.first) const SizedBox(width: 8),
          ChoiceChip(
            label: Text(period.label),
            selected: _period == period,
            showCheckmark: false,
            onSelected: (_) => setState(() => _period = period),
            backgroundColor: const Color(0xFF2A2A2A),
            selectedColor: Colors.white,
            side: BorderSide.none,
            shape: const StadiumBorder(),
            labelStyle: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _period == period ? Colors.black : SpColor.text,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ],
    );
  }

  Widget _hero(ListeningSummary summary) {
    final genre = summary.topGenre;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [SpColor.green.withValues(alpha: 0.30), SpColor.card],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ПРОСЛУШАНО',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: SpColor.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _fmtListening(summary.totalTime),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.graphic_eq_rounded,
                    size: 15,
                    color: SpColor.greenBright,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      genre == null
                          ? _period.caption
                          : 'Чаще всего — ${genre.label} · '
                                '${_percent(summary, genre.weight)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MiniStat(
                value: '${summary.plays}',
                label: _playsWord(summary.plays),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MiniStat(
                value: '${summary.uniqueArtists}',
                label: 'исполнителей',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MiniStat(
                value: '${summary.uniqueTracks}',
                label: 'треков',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _genresSection(ListeningSummary summary) {
    final slices = _genreSlices(summary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SpSectionHeader(title: 'Жанры'),
        const SizedBox(height: 4),
        Text(
          'Как распределяется ваше время между жанрами ${_period.caption}.',
          style: const TextStyle(
            fontSize: 12,
            color: SpColor.textSecondary,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(
            color: SpColor.card.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final donut = _GenreDonut(slices: slices);
              final legend = Column(
                children: [
                  for (var i = 0; i < slices.length; i++)
                    _GenreLegendRow(slice: slices[i], index: i),
                ],
              );
              if (box.maxWidth < 400) {
                return Column(
                  children: [
                    Center(child: donut),
                    const SizedBox(height: 18),
                    legend,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  donut,
                  const SizedBox(width: 24),
                  Expanded(child: legend),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _artistsSection(ListeningSummary summary) {
    final artists = summary.artists.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SpSectionHeader(title: 'Любимые исполнители'),
        const SizedBox(height: 6),
        for (var i = 0; i < artists.length; i++)
          _RankRow(
            rank: i + 1,
            title: artists[i].name,
            subtitle:
                '${artists[i].plays} ${_playsWord(artists[i].plays)} · '
                '${_fmtCompact(artists[i].time)}',
            leading: _InitialOrb(name: artists[i].name),
          ),
      ],
    );
  }

  Widget _tracksSection(ListeningSummary summary) {
    final tracks = summary.tracks.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SpSectionHeader(title: 'Чаще всего слушаете'),
        const SizedBox(height: 8),
        for (var i = 0; i < tracks.length; i++)
          _TopTrackRow(
            stat: tracks[i],
            onTap: () => _playTop(summary.tracks, i),
          ),
      ],
    );
  }

  Widget _hoursSection(ListeningSummary summary) {
    final max = summary.byHour.fold<int>(0, (m, v) => v > m ? v : m);
    if (max <= 0) return const SizedBox.shrink();
    final preferred = _preferredHours(summary.byHour);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SpSectionHeader(title: 'Когда вы слушаете'),
        const SizedBox(height: 4),
        Text(
          preferred.isEmpty
              ? 'Распределение по часам суток'
              : 'Чаще всего — $preferred',
          style: const TextStyle(fontSize: 12, color: SpColor.textSecondary),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
          decoration: BoxDecoration(
            color: SpColor.card.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 74,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var hour = 0; hour < 24; hour++) ...[
                      if (hour > 0) const SizedBox(width: 3),
                      Expanded(
                        child: _HourBar(
                          value: summary.byHour[hour] / max,
                          active: summary.byHour[hour] > 0,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('00', style: _hourLabelStyle),
                  Text('06', style: _hourLabelStyle),
                  Text('12', style: _hourLabelStyle),
                  Text('18', style: _hourLabelStyle),
                  Text('23', style: _hourLabelStyle),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _emptyStats() {
    return FutureBuilder<List<YmTrack>>(
      future: _likedFuture,
      builder: (context, snap) {
        final liked = snap.data ?? const <YmTrack>[];
        final taste = _likedGenres(liked);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: SpColor.card,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.insights_rounded,
                        size: 20,
                        color: SpColor.greenBright,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Статистика начинает собираться',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Включите любой трек — здесь появятся жанры, исполнители '
                    'и время прослушивания. Чем больше музыки, тем точнее '
                    'анализ вашего вкуса.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SpColor.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            if (taste.isNotEmpty) ...[
              const SizedBox(height: 26),
              const SpSectionHeader(title: 'Вкус по избранному'),
              const SizedBox(height: 2),
              Text(
                '${tracksCount(liked.length)} в «Мне нравится»',
                style: const TextStyle(
                  fontSize: 12,
                  color: SpColor.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              for (final item in taste.take(7))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _StatBar(
                    label: item.label,
                    trailing: '${item.count} из ${liked.length}',
                    share: liked.isEmpty ? 0 : item.count / liked.length,
                    highlighted: item == taste.first,
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  String _percent(ListeningSummary summary, int weight) =>
      '${(summary.share(weight) * 100).round()}%';

  String _preferredHours(List<int> byHour) {
    var best = 0;
    var bestValue = 0;
    for (var i = 0; i < byHour.length; i++) {
      if (byHour[i] > bestValue) {
        bestValue = byHour[i];
        best = i;
      }
    }
    if (bestValue == 0) return '';
    final from = best.toString().padLeft(2, '0');
    final to = ((best + 1) % 24).toString().padLeft(2, '0');
    return '$from:00–$to:00';
  }
}

const TextStyle _hourLabelStyle = TextStyle(
  fontSize: 9.5,
  color: SpColor.textMuted,
);

const List<Color> _genreColors = [
  Color(0xFF1ED760),
  Color(0xFF7CB8FF),
  Color(0xFFFFC857),
  Color(0xFFFF8A8A),
  Color(0xFFB58CFF),
  Color(0xFF57D6C7),
  Color(0xFF6E6E6E),
];

class _GenreSlice {
  const _GenreSlice({
    required this.label,
    required this.share,
    required this.seconds,
  });

  final String label;
  final double share;
  final int seconds;

  Duration get time => Duration(seconds: seconds);
  String get percent => '${(share * 100).round()}%';
}

List<_GenreSlice> _genreSlices(ListeningSummary summary) {
  if (summary.totalWeight <= 0 || summary.genres.isEmpty) {
    return const [];
  }
  final top = summary.genres.take(6).toList();
  final rest = summary.genres.skip(6).toList();
  final slices = <_GenreSlice>[
    for (final genre in top)
      _GenreSlice(
        label: genre.label,
        share: summary.share(genre.weight),
        seconds: genre.seconds,
      ),
  ];
  if (rest.isNotEmpty) {
    var weight = 0;
    var seconds = 0;
    for (final genre in rest) {
      weight += genre.weight;
      seconds += genre.seconds;
    }
    slices.add(
      _GenreSlice(
        label: 'Другое',
        share: summary.share(weight),
        seconds: seconds,
      ),
    );
  }
  return slices;
}

class _GenreDonut extends StatelessWidget {
  const _GenreDonut({required this.slices});

  final List<_GenreSlice> slices;

  @override
  Widget build(BuildContext context) {
    final top = slices.isEmpty ? null : slices.first;
    return SizedBox(
      width: 172,
      height: 172,
      child: CustomPaint(
        painter: _GenreDonutPainter(slices),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  top?.percent ?? '0%',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  top?.label ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: SpColor.textSecondary,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreDonutPainter extends CustomPainter {
  const _GenreDonutPainter(this.slices);

  final List<_GenreSlice> slices;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 12;
    const stroke = 16.0;
    final background = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: 0.06);
    canvas.drawCircle(center, radius, background);
    if (slices.isEmpty) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    var start = -math.pi / 2;
    const gap = 0.045;
    for (var i = 0; i < slices.length; i++) {
      final full = 2 * math.pi * slices[i].share;
      final sweep = math.max(full - gap, 0.015);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = _genreColors[i % _genreColors.length];
      canvas.drawArc(rect, start + gap / 2, sweep, false, paint);
      start += full;
    }
  }

  @override
  bool shouldRepaint(_GenreDonutPainter oldDelegate) =>
      oldDelegate.slices != slices;
}

class _GenreLegendRow extends StatelessWidget {
  const _GenreLegendRow({required this.slice, required this.index});

  final _GenreSlice slice;
  final int index;

  @override
  Widget build(BuildContext context) {
    final color = _genreColors[index % _genreColors.length];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              slice.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: index == 0 ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            slice.percent,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(
              _fmtCompact(slice.time),
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: SpColor.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: SpColor.card.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              color: SpColor.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBar extends StatelessWidget {
  const _StatBar({
    required this.label,
    required this.trailing,
    required this.share,
    this.highlighted = false,
  });

  final String label;
  final String trailing;
  final double share;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              trailing,
              style: const TextStyle(
                fontSize: 11.5,
                color: SpColor.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: share.clamp(0.04, 1.0),
            minHeight: 7,
            backgroundColor: Colors.white.withValues(alpha: 0.07),
            valueColor: AlwaysStoppedAnimation<Color>(
              highlighted
                  ? SpColor.greenBright
                  : SpColor.green.withValues(alpha: 0.8),
            ),
          ),
        ),
      ],
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.title,
    required this.subtitle,
    this.leading,
  });

  final int rank;
  final String title;
  final String subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: SpColor.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: SpColor.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InitialOrb extends StatelessWidget {
  const _InitialOrb({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [spSeedColor(name).withValues(alpha: 0.9), SpColor.cardHover],
        ),
      ),
      child: Text(
        letter,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _TopTrackRow extends StatelessWidget {
  const _TopTrackRow({required this.stat, required this.onTap});

  final TrackStat stat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final track = stat.event;
    final coverUrl = track.toTrack().coverUrl('100x100');
    final plays = _playsWord(stat.plays);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Row(
            children: [
              CoverArt(url: coverUrl, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artists,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${stat.plays} $plays',
                style: const TextStyle(fontSize: 11, color: SpColor.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HourBar extends StatelessWidget {
  const _HourBar({required this.value, required this.active});

  final double value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final height = value <= 0 ? 3.0 : 6.0 + value * 54.0;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: active
                ? [SpColor.greenBright, SpColor.green.withValues(alpha: 0.45)]
                : [
                    Colors.white.withValues(alpha: 0.10),
                    Colors.white.withValues(alpha: 0.04),
                  ],
          ),
        ),
      ),
    );
  }
}

class _TasteGenre {
  const _TasteGenre(this.label, this.count);

  final String label;
  final int count;
}

List<_TasteGenre> _likedGenres(List<YmTrack> liked) {
  final counts = <String, int>{};
  for (final track in liked) {
    final key = track.genre == null || track.genre!.isEmpty
        ? 'other'
        : track.genre!;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final labels = <String, String>{
    for (final entry in counts.keys.toList()) entry: _genreLabel(entry),
  };
  final out = counts.entries
      .map((entry) => _TasteGenre(labels[entry.key]!, entry.value))
      .toList();
  out.sort((a, b) => b.count.compareTo(a.count));
  return out;
}

String _genreLabel(String slug) {
  // Жанры приходят идентификаторами — переводим их в подписи.
  return Genres.label(slug);
}

String _fmtListening(Duration d) {
  if (d.inSeconds < 60) return 'меньше минуты';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  if (hours == 0) return '$minutes мин';
  return minutes == 0 ? '$hours ч' : '$hours ч $minutes мин';
}

String _fmtCompact(Duration d) {
  if (d.inSeconds < 60) return '<1 мин';
  if (d.inMinutes < 60) return '${d.inMinutes} мин';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  return minutes == 0 ? '$hours ч' : '$hours ч $minutes мин';
}

String _playsWord(int n) {
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) return 'прослушиваний';
  if (mod10 == 1) return 'прослушивание';
  if (mod10 >= 2 && mod10 <= 4) return 'прослушивания';
  return 'прослушиваний';
}
