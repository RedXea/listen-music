import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import 'artist_screen.dart';
import 'player_bar.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_menu.dart';
import 'wave_settings_sheet.dart';
import 'widgets/track_tile.dart';

/// Универсальный экран подборки: «Мне нравится», «Мой поток», плейлист.
class TrackListScreen extends StatefulWidget {
  const TrackListScreen({
    super.key,
    required this.title,
    required this.load,
    required this.player,
    this.subtitle,
    this.icon,
    this.coverUri,
    this.label,
    this.wave = false,
    this.loadMore,
    this.initial,
    this.prefetch,
    this.emptyLabel,
    this.extraSlivers,
    this.actionsBuilder,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final String? coverUri;
  final String? label;
  final bool wave;

  /// Готовая подборка (например, превью с главной): показывается сразу,
  /// без ожидания сети.
  final List<YmTrack>? initial;

  /// Заранее тянет следующую партию для бесконечных подборок.
  final VoidCallback? prefetch;

  /// Текст для пустого результата.
  final String? emptyLabel;

  /// Блоки над списком треков (например, все альбомы исполнителя).
  /// Виджеты должны быть sliver-ами: встраиваются в общий CustomScrollView.
  final List<Widget> Function()? extraSlivers;

  /// Кнопки в правой части шапки (например, «Нравится» у альбома).
  final List<Widget> Function()? actionsBuilder;

  /// Для бесконечных подборок (например, «Мой поток»): следующая партия
  /// треков, которая добавляется при прокрутке к концу списка.
  final Future<List<YmTrack>> Function()? loadMore;

  final Future<List<YmTrack>> Function() load;
  final PlayerController player;

  @override
  State<TrackListScreen> createState() => _TrackListScreenState();
}

class _TrackListScreenState extends State<TrackListScreen> {
  late Future<List<YmTrack>> _future;
  int _libraryRevision = 0;

  final ScrollController _scroll = ScrollController();
  final List<YmTrack> _extra = <YmTrack>[];
  final Set<String> _seen = <String>{};
  bool _loadingMore = false;
  bool _exhausted = false;
  int _emptyRounds = 0;

  Future<List<YmTrack>> _initialFuture() {
    final initial = widget.initial;
    if (initial != null && initial.isNotEmpty) {
      _seen.addAll(initial.map((t) => t.trackId));
      _warm(initial);
      widget.prefetch?.call();
      // Список уже есть — рисуем его в первом же кадре.
      return SynchronousFuture<List<YmTrack>>(initial);
    }
    return _loadInitial();
  }

  Future<List<YmTrack>> _loadInitial() async {
    final list = await widget.load();
    _seen.addAll(list.map((t) => t.trackId));
    _warm(list);
    widget.prefetch?.call();
    return list;
  }

  void _warm(List<YmTrack> list) {
    for (final t in list.take(3)) {
      widget.player.warmStream(t);
    }
  }

  @override
  void initState() {
    super.initState();
    _future = _initialFuture();
    _libraryRevision = widget.player.libraryRevision;
    widget.player.addListener(_onPlayerChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    if (_libraryRevision != widget.player.libraryRevision) {
      _libraryRevision = widget.player.libraryRevision;
      setState(() {
        _extra.clear();
        _seen.clear();
        _exhausted = false;
        _emptyRounds = 0;
        _future = _initialFuture();
      });
      return;
    }
    setState(() {});
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (widget.loadMore == null || _loadingMore || _exhausted) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 700) _loadMore();
  }

  Future<void> _loadMore() async {
    final loadMore = widget.loadMore;
    if (loadMore == null || _loadingMore || _exhausted) return;
    setState(() => _loadingMore = true);
    try {
      final more = await loadMore();
      if (!mounted) return;
      final fresh = <YmTrack>[];
      for (final t in more) {
        if (_seen.add(t.trackId)) fresh.add(t);
      }
      setState(() {
        _extra.addAll(fresh);
        _emptyRounds = fresh.isEmpty ? _emptyRounds + 1 : 0;
        // Две пустые партии подряд — показываем кнопку «Продолжить»,
        // чтобы не долбить сервер на каждом пикселе прокрутки.
        _exhausted = _emptyRounds >= 2;
      });
      // Следующая партия уже греется, пока пользователь листает.
      widget.prefetch?.call();
    } catch (_) {
      if (mounted) setState(() => _exhausted = true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _resumeFeed() {
    setState(() {
      _exhausted = false;
      _emptyRounds = 0;
    });
    _loadMore();
  }

  void _openArtist(YmTrack track) {
    openArtist(
      context,
      api: widget.player.api,
      player: widget.player,
      artist: track.primaryArtist,
    );
  }

  Future<void> _showMenu(YmTrack track) async {
    await showTrackMenu(context, player: widget.player, track: track);
  }

  Future<void> _playAll(List<YmTrack> tracks, {bool shuffled = false}) async {
    if (tracks.isEmpty) return;
    final list = shuffled ? (List.of(tracks)..shuffle()) : tracks;
    await widget.player.playQueue(list, 0, wave: widget.wave);
    if (!mounted) return;
    final err = widget.player.error;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _playAt(List<YmTrack> tracks, int index) async {
    await widget.player.playQueue(tracks, index, wave: widget.wave);
    if (!mounted) return;
    final err = widget.player.error;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = widget.icon == Icons.favorite
        ? SpColor.liked
        : widget.wave
        ? SpColor.green
        : spSeedColor(widget.title);
    return Scaffold(
      backgroundColor: SpColor.bg,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: IconButton(
          tooltip: 'Назад',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: widget.actionsBuilder?.call() ?? const [],
      ),
      body: FutureBuilder<List<YmTrack>>(
        future: _future,
        builder: (context, snap) {
          final base = snap.data ?? const <YmTrack>[];
          final tracks = base.isEmpty ? _extra : <YmTrack>[...base, ..._extra];
          final loading =
              snap.connectionState != ConnectionState.done && !snap.hasData;
          return Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 430,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: spHeaderGradient(seed)),
                ),
              ),
              CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height:
                          MediaQuery.paddingOf(context).top + kToolbarHeight,
                    ),
                  ),
                  SliverToBoxAdapter(child: _header(tracks, seed)),
                  ...?widget.extraSlivers?.call(),
                  if (loading)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: SpColor.green,
                          ),
                        ),
                      ),
                    )
                  else if (snap.hasError)
                    SliverToBoxAdapter(child: _errorBlock())
                  else if (tracks.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            widget.emptyLabel ?? 'Здесь пока пусто',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: SpColor.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(child: _listHeader()),
                    // Ленивый список: даже 200 треков строятся по мере
                    // прокрутки, а не все сразу.
                    SliverList.builder(
                      itemCount: tracks.length,
                      itemBuilder: (context, i) {
                        final t = tracks[i];
                        final current =
                            widget.player.current?.trackId == t.trackId;
                        return TrackTile(
                          track: t,
                          isCurrent: current,
                          playing: widget.player.playing,
                          leadingNumber: i + 1,
                          showCover: false,
                          onTap: () => _playAt(tracks, i),
                          onArtistTap: () => _openArtist(t),
                          onMore: () => _showMenu(t),
                        );
                      },
                    ),
                    SliverToBoxAdapter(child: Column(children: _footer())),
                  ],
                  SliverToBoxAdapter(
                    child: SizedBox(height: widget.wave ? 96 : 28),
                  ),
                ],
              ),
              if (widget.wave)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: Center(child: _waveSettingsButton()),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: PlayerBar(controller: widget.player),
    );
  }

  /// Кнопка над плеером: открывает фильтры «Моего потока».
  Widget _waveSettingsButton() {
    final filters = widget.player.waveFilters;
    return Material(
      color: SpColor.cardHover,
      borderRadius: BorderRadius.circular(30),
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showWaveSettings(context, widget.player),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 18, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 17,
                  color: filters.isDefault
                      ? SpColor.textSecondary
                      : SpColor.green,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    filters.isDefault
                        ? 'Настроить'
                        : 'Настроить: ${filters.summary}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: filters.isDefault ? SpColor.text : SpColor.green,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Низ бесконечной подборки: индикатор догрузки и кнопка продолжения.
  List<Widget> _footer() {
    if (widget.loadMore == null) return const <Widget>[];
    if (_loadingMore) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 22),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: SpColor.green,
              ),
            ),
          ),
        ),
      ];
    }
    if (_exhausted) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Center(
            child: TextButton(
              onPressed: _resumeFeed,
              style: TextButton.styleFrom(foregroundColor: SpColor.text),
              child: const Text('Продолжить поток'),
            ),
          ),
        ),
      ];
    }
    return const [
      Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            'Прокрутите дальше — поток продолжится',
            style: TextStyle(fontSize: 12, color: SpColor.textMuted),
          ),
        ),
      ),
    ];
  }

  Widget _listHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(
                width: 30,
                child: Text(
                  '#',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: SpColor.textSecondary),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Название',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: SpColor.textSecondary,
                  ),
                ),
              ),
              const Icon(
                Icons.schedule,
                size: 15,
                color: SpColor.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: SpColor.divider),
        ],
      ),
    );
  }

  Widget _header(List<YmTrack> tracks, Color seed) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 760;
    final coverSize = wide ? 220.0 : math.min(width * 0.56, 210.0);
    final extra = widget.subtitle;
    final count = tracks.isEmpty
        ? (extra ?? '')
        : widget.wave
        ? '${tracksCount(tracks.length)} · поток продолжается'
        : [
            tracksCount(tracks.length),
            if (extra != null && extra.isNotEmpty) extra,
          ].join(' · ');
    final label =
        widget.label ??
        (widget.icon == Icons.favorite ? 'КОЛЛЕКЦИЯ' : 'ПЛЕЙЛИСТ');

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: Colors.white70,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: wide ? 42 : 28,
            fontWeight: FontWeight.bold,
            letterSpacing: -1,
            height: 1.08,
          ),
        ),
        if (count.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            count,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              color: SpColor.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            SpPlayButton(
              size: 56,
              onPressed: tracks.isEmpty ? null : () => _playAll(tracks),
              tooltip: 'Слушать',
            ),
            const SizedBox(width: 12),
            Text(
              'Слушать',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tracks.isEmpty ? SpColor.textMuted : SpColor.text,
              ),
            ),
            const SizedBox(width: 10),
            SpIconButton(
              icon: Icons.shuffle,
              tooltip: 'Перемешать и слушать',
              iconSize: 24,
              onPressed: tracks.isEmpty
                  ? null
                  : () => _playAll(tracks, shuffled: true),
            ),
          ],
        ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 32 : 20, 4, wide ? 32 : 20, 20),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _cover(coverSize, seed),
                const SizedBox(width: 24),
                Expanded(child: info),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _cover(coverSize, seed)),
                const SizedBox(height: 18),
                info,
              ],
            ),
    );
  }

  Widget _cover(double size, Color seed) {
    final uri = widget.coverUri;
    if (uri != null && uri.isNotEmpty) {
      return CoverArt(
        url: 'https://${uri.replaceAll('%%', '600x600')}',
        size: size,
        radius: 8,
      );
    }

    final liked = widget.icon == Icons.favorite;
    final wave = widget.icon == Icons.waves;
    final colors = liked
        ? const [SpColor.liked, SpColor.likedLight]
        : wave
        ? const [SpColor.green, Color(0xFF0E5C2E)]
        : [seed, Color.lerp(seed, Colors.black, 0.45)!];

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(
        widget.icon ?? Icons.queue_music,
        size: size * 0.34,
        color: Colors.white,
      ),
    );
  }

  Widget _errorBlock() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        children: [
          Text(
            'Не удалось загрузить треки.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: SpColor.textSecondary),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              _future = widget.load();
            }),
            child: const Text('Повторить'),
          ),
        ],
      ),
    );
  }
}
