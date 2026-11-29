import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/wave_feed.dart';
import '../core/wave_filters.dart';
import '../core/ym_api.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'player_controller.dart';
import 'playlist_screen.dart';
import 'theme.dart';
import 'track_list_screen.dart';
import 'track_menu.dart';
import 'wave_settings_sheet.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/track_tile.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({
    super.key,
    required this.api,
    required this.account,
    required this.player,
    required this.onOpenSearch,
    required this.onOpenCollection,
    required this.onOpenProfile,
    this.refreshEpoch = 0,
  });

  final YmApi api;
  final YmAccount account;
  final PlayerController player;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenCollection;
  final VoidCallback onOpenProfile;

  /// Меняется при переключении вкладок — данные перезагружаются.
  final int refreshEpoch;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeData {
  const _HomeData(this.wave, this.liked, this.playlists, this.shelves);

  final List<YmTrack> wave;
  final List<YmTrack> liked;
  final List<YmPlaylist> playlists;
  final YmHomeShelves shelves;
}

class _HomeTabState extends State<HomeTab> {
  late Future<_HomeData> _future = _load();
  bool _startingWave = false;
  int _libraryRevision = 0;
  int _waveFiltersRevision = 0;

  static const _previewCount = 6;

  @override
  void initState() {
    super.initState();
    _libraryRevision = widget.player.libraryRevision;
    _waveFiltersRevision = widget.player.waveFiltersRevision;
    widget.player.addListener(_onPlayerChanged);
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(HomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshEpoch != widget.refreshEpoch) {
      _reload();
    }
  }

  void _onPlayerChanged() {
    if (_waveFiltersRevision != widget.player.waveFiltersRevision) {
      _waveFiltersRevision = widget.player.waveFiltersRevision;
      _waveCache = null;
      _reload(newWave: true);
      return;
    }
    if (_libraryRevision == widget.player.libraryRevision) {
      // Перерисовка подсветки текущего трека.
      if (mounted) setState(() {});
      return;
    }
    _libraryRevision = widget.player.libraryRevision;
    _reload();
  }

  void _reload({bool newWave = false}) {
    if (!mounted) return;
    setState(() {
      _future = _load(newWave: newWave);
    });
  }

  List<YmTrack>? _waveCache;
  DateTime? _waveFetchedAt;
  List<YmTrack>? _likedCache;
  DateTime? _likedFetchedAt;
  List<YmPlaylist>? _playlistsCache;
  DateTime? _playlistsFetchedAt;
  YmHomeShelves? _shelvesCache;
  DateTime? _shelvesFetchedAt;

  Future<_HomeData> _load({bool newWave = false}) async {
    final now = DateTime.now();
    final cached = _waveCache;
    final stale =
        _waveFetchedAt == null ||
        now.difference(_waveFetchedAt!) > const Duration(minutes: 10);
    final fresh = newWave || cached == null || stale;
    final waveFuture = fresh
        ? _safeTracks(() => widget.player.wavePreview())
        : Future.value(cached);

    final liked = _likedCache;
    final likedFresh =
        liked != null &&
        _likedFetchedAt != null &&
        now.difference(_likedFetchedAt!) < const Duration(minutes: 3);
    final likedFuture = likedFresh
        ? Future<List<YmTrack>>.value(liked)
        : _safeTracks(() => widget.api.likedTracks(widget.account.uid));

    final playlists = _playlistsCache;
    final playlistsFresh =
        playlists != null &&
        _playlistsFetchedAt != null &&
        now.difference(_playlistsFetchedAt!) < const Duration(minutes: 2);
    final playlistsFuture = playlistsFresh
        ? Future<List<YmPlaylist>>.value(playlists)
        : _safePlaylists();

    final shelves = _shelvesCache;
    final shelvesFresh =
        shelves != null &&
        _shelvesFetchedAt != null &&
        now.difference(_shelvesFetchedAt!) < const Duration(minutes: 10);
    final shelvesFuture = shelvesFresh
        ? Future<YmHomeShelves>.value(shelves)
        : _safeShelves();

    final res = await Future.wait<dynamic>([
      waveFuture,
      likedFuture,
      playlistsFuture,
      shelvesFuture,
    ]);
    if (fresh) {
      _waveCache = res[0] as List<YmTrack>;
      _waveFetchedAt = DateTime.now();
    }
    if (!likedFresh) {
      _likedCache = res[1] as List<YmTrack>;
      _likedFetchedAt = DateTime.now();
    }
    if (!playlistsFresh) {
      _playlistsCache = res[2] as List<YmPlaylist>;
      _playlistsFetchedAt = DateTime.now();
    }
    if (!shelvesFresh) {
      _shelvesCache = res[3] as YmHomeShelves;
      _shelvesFetchedAt = DateTime.now();
    }
    final wave = res[0] as List<YmTrack>;
    // Первые треки потока готовы к мгновенному запуску.
    for (final t in wave.take(3)) {
      widget.player.warmStream(t);
    }
    return _HomeData(
      wave,
      res[1] as List<YmTrack>,
      res[2] as List<YmPlaylist>,
      res[3] as YmHomeShelves,
    );
  }

  Future<List<YmTrack>> _safeTracks(Future<List<YmTrack>> Function() f) async {
    try {
      return await f();
    } catch (e) {
      await diagLog('HOME_TRACKS_ERROR $e');
      return const [];
    }
  }

  Future<List<YmPlaylist>> _safePlaylists() async {
    try {
      return await widget.api.playlists(
        widget.account.login,
        widget.account.uid,
      );
    } catch (e) {
      await diagLog('HOME_PLAYLISTS_ERROR $e');
      return const [];
    }
  }

  Future<YmHomeShelves> _safeShelves() async {
    try {
      return await widget.api.homeShelves();
    } catch (e) {
      await diagLog('HOME_SHELVES_ERROR $e');
      return const YmHomeShelves();
    }
  }

  Future<void> _refresh() async {
    _shelvesFetchedAt = null;
    setState(() {
      _future = _load(newWave: true);
    });
    await _future;
  }

  Future<void> _startWave() async {
    if (_startingWave) return;
    setState(() => _startingWave = true);
    final cached = _waveCache;
    if (cached != null && cached.isNotEmpty) {
      // Превью уже на главной — играем его сразу, без новой сессии радио.
      await widget.player.playQueue(cached, 0, wave: true);
    } else {
      await widget.player.playWave();
    }
    if (!mounted) return;
    setState(() => _startingWave = false);
    _showError();
  }

  Future<void> _playWaveTrack(List<YmTrack> wave, int index) async {
    await widget.player.playQueue(wave, index, wave: true);
    if (!mounted) return;
    _showError();
  }

  void _showError() {
    final err = widget.player.error;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _openLiked() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrackListScreen(
          title: 'Мне нравится',
          label: 'КОЛЛЕКЦИЯ',
          icon: Icons.favorite,
          load: () => widget.api.likedTracks(widget.account.uid),
          player: widget.player,
        ),
      ),
    );
    if (mounted) {
      _likedFetchedAt = null;
      _reload();
    }
  }

  Future<void> _openAllWave() async {
    final initial = _waveCache;
    final feed = WaveFeed(
      api: widget.api,
      history: widget.player.history,
      mixer: widget.player.waveMixer,
      filters: () => widget.player.waveFilters,
      seed: initial ?? const <YmTrack>[],
    );
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrackListScreen(
          title: 'Мой поток',
          label: 'ВЕСЬ КАТАЛОГ ТРЕКОВ',
          icon: Icons.waves,
          wave: true,
          initial: initial,
          load: () => feed.next(target: 24),
          loadMore: () => feed.next(target: 16),
          prefetch: () => feed.prefetch(target: 16),
          player: widget.player,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openAlbum(YmAlbum album) async {
    await openAlbum(
      context,
      api: widget.api,
      player: widget.player,
      album: album,
    );
  }

  Future<void> _openChart(List<YmTrack> chart) async {
    if (chart.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrackListScreen(
          title: 'Чарт',
          label: 'ТОП ТРЕКОВ',
          icon: Icons.trending_up_rounded,
          initial: chart,
          load: () async => chart,
          player: widget.player,
        ),
      ),
    );
  }

  Future<void> _playChart(List<YmTrack> chart, int index) async {
    await widget.player.playQueue(chart, index);
    if (!mounted) return;
    _showError();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 5) return 'Доброй ночи';
    if (h < 12) return 'Доброе утро';
    if (h < 18) return 'Добрый день';
    return 'Добрый вечер';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        color: SpColor.green,
        backgroundColor: SpColor.cardHover,
        child: FutureBuilder<_HomeData>(
          future: _future,
          builder: (context, snap) {
            final data = snap.data;
            return LayoutBuilder(
              builder: (context, box) {
                final pad = box.maxWidth >= 900 ? 32.0 : 16.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1380),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(pad, 18, pad, 36),
                      children: [
                        _header(),
                        const SizedBox(height: 22),
                        _waveHero(),
                        const SizedBox(height: 22),
                        if (data != null) ...[
                          ..._content(data),
                        ] else if (snap.hasError)
                          _errorBlock()
                        else
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 44),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: SpColor.green,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  List<Widget> _content(_HomeData data) {
    return [
      _LikedCard(count: data.liked.length, onTap: _openLiked),
      if (data.shelves.newReleases.isNotEmpty) ...[
        const SizedBox(height: 28),
        const SpSectionHeader(title: 'Новые релизы'),
        const SizedBox(height: 12),
        _albumsShelf(data.shelves.newReleases),
      ],
      if (data.shelves.chart.isNotEmpty) ...[
        const SizedBox(height: 28),
        SpSectionHeader(
          title: 'Топ треков',
          actionLabel: 'Весь чарт',
          onAction: () => _openChart(data.shelves.chart),
        ),
        const SizedBox(height: 6),
        ...List.generate(
          data.shelves.chart.length > 5 ? 5 : data.shelves.chart.length,
          (i) {
            final t = data.shelves.chart[i];
            return TrackTile(
              track: t,
              isCurrent: widget.player.current?.trackId == t.trackId,
              playing: widget.player.playing,
              onTap: () => _playChart(data.shelves.chart, i),
              onArtistTap: () => openArtist(
                context,
                api: widget.api,
                player: widget.player,
                artist: t.primaryArtist,
              ),
              onMore: () =>
                  showTrackMenu(context, player: widget.player, track: t),
            );
          },
        ),
      ],
      const SizedBox(height: 26),
      // Тап по заголовку и ссылка «Все» открывают бесконечный список —
      // весь каталог треков потока, а не только превью на главной.
      SpSectionHeader(
        title: 'Треки потока',
        actionLabel: 'Весь каталог',
        onAction: _openAllWave,
      ),
      const SizedBox(height: 6),
      if (data.wave.isEmpty)
        widget.player.waveFilters.isDefault
            ? _emptyCard(
                'Поток пока не загрузился',
                'Проверьте соединение и попробуйте снова.',
                actionLabel: 'Повторить',
                onAction: _refresh,
              )
            : _emptyCard(
                'Под фильтры ничего не нашлось',
                'Измените язык или уберите лишние ограничения.',
                actionLabel: 'Сбросить фильтры',
                onAction: () =>
                    widget.player.setWaveFilters(const WaveFilters()),
                secondaryLabel: 'Повторить',
                onSecondary: _refresh,
              )
      else
        ...List.generate(
          data.wave.length > _previewCount ? _previewCount : data.wave.length,
          (i) {
            final t = data.wave[i];
            return TrackTile(
              track: t,
              isCurrent: widget.player.current?.trackId == t.trackId,
              playing: widget.player.playing,
              onTap: () => _playWaveTrack(data.wave, i),
              onArtistTap: () => openArtist(
                context,
                api: widget.api,
                player: widget.player,
                artist: t.primaryArtist,
              ),
              onMore: () =>
                  showTrackMenu(context, player: widget.player, track: t),
            );
          },
        ),
      if (data.playlists.isNotEmpty) ...[
        const SizedBox(height: 28),
        const SpSectionHeader(title: 'Мои плейлисты'),
        const SizedBox(height: 12),
        _playlistsShelf(data.playlists),
      ],
      if (data.shelves.popularPlaylists.isNotEmpty) ...[
        const SizedBox(height: 28),
        const SpSectionHeader(title: 'Популярные плейлисты'),
        const SizedBox(height: 12),
        _playlistsShelf(data.shelves.popularPlaylists),
      ],
      const SizedBox(height: 12),
    ];
  }

  Future<void> _openPlaylist(YmPlaylist p) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlaylistScreen(api: widget.api, playlist: p, player: widget.player),
      ),
    );
    if (mounted) {
      _playlistsFetchedAt = null;
      _reload();
    }
  }

  Widget _header() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _greeting,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  height: 1.12,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                widget.account.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: SpColor.textSecondary,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Поиск',
          onPressed: widget.onOpenSearch,
          iconSize: 27,
          color: SpColor.text,
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: 'Коллекция',
          onPressed: widget.onOpenCollection,
          iconSize: 25,
          color: SpColor.text,
          icon: const Icon(Icons.library_music_outlined),
        ),
        const SizedBox(width: 2),
        _ProfileOrb(onTap: widget.onOpenProfile),
      ],
    );
  }

  Widget _waveHero() {
    final player = widget.player;
    // Если сейчас играет именно поток, кнопка становится паузой: тап
    // останавливает музыку, повторный — продолжает. Любая другая очередь
    // снова запускает поток с начала.
    final active = player.waveMode && player.current != null;
    return _WaveHero(
      loading: _startingWave,
      playing: active && player.playing,
      active: active,
      filters: player.waveFilters,
      onPlay: active ? player.toggle : _startWave,
      onConfigure: () => showWaveSettings(context, player),
    );
  }

  Widget _albumsShelf(List<YmAlbum> albums) {
    return SizedBox(
      height: 232,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: albums.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final album = albums[i];
          return SizedBox(
            width: 168,
            child: SpCard(
              padding: const EdgeInsets.all(10),
              onTap: () => _openAlbum(album),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CoverArt(
                    url: album.coverUrl('400x400'),
                    size: 148,
                    radius: 6,
                  ),
                  const SizedBox(height: 9),
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    album.artists,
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
          );
        },
      ),
    );
  }

  Widget _playlistsShelf(List<YmPlaylist> playlists) {
    return SizedBox(
      height: 206,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: playlists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final p = playlists[i];
          return SizedBox(
            width: 156,
            child: SpCard(
              padding: const EdgeInsets.all(10),
              onTap: () => _openPlaylist(p),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PlaylistCover(
                    source: playlistCoverSource(
                      p,
                      widget.player.playlistCover(p),
                    ),
                    size: 136,
                    radius: 6,
                  ),
                  const SizedBox(height: 9),
                  Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tracksCount(p.trackCount),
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
          );
        },
      ),
    );
  }

  Widget _emptyCard(
    String title,
    String subtitle, {
    String? actionLabel,
    VoidCallback? onAction,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SpColor.card,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12.5,
              color: SpColor.textSecondary,
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 40),
                    foregroundColor: SpColor.text,
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(actionLabel),
                ),
                if (secondaryLabel != null) ...[
                  const SizedBox(width: 18),
                  TextButton(
                    onPressed: onSecondary,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 40),
                      foregroundColor: SpColor.textSecondary,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(secondaryLabel),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _errorBlock() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          const Text(
            'Не удалось загрузить данные',
            style: TextStyle(color: SpColor.textSecondary),
          ),
          const SizedBox(height: 6),
          TextButton(onPressed: _refresh, child: const Text('Повторить')),
        ],
      ),
    );
  }
}

/// Карточка «Избранные треки»: зелёный квадрат с сердцем и счётчиком.
class _LikedCard extends StatelessWidget {
  const _LikedCard({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF242424),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              Container(
                width: 64,
                height: 64,
                color: const Color(0xFF33C06D),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.favorite_rounded,
                  size: 29,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Избранные треки',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tracksCount(count),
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
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// Тёмная круглая кнопка профиля — как в макете, без цветных инициалов.
class _ProfileOrb extends StatelessWidget {
  const _ProfileOrb({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Профиль',
      child: Material(
        color: const Color(0xFF262626),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: const SizedBox(
            width: 46,
            height: 46,
            child: Icon(
              Icons.person_outline_rounded,
              size: 26,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// Hero «Мой Поток»: карточка с живым зелёным куполом-свечением и большой
/// белой кнопкой play — как в макете.
class _WaveHero extends StatefulWidget {
  const _WaveHero({
    required this.loading,
    required this.playing,
    required this.active,
    required this.filters,
    required this.onPlay,
    required this.onConfigure,
  });

  final bool loading;

  /// Поток сейчас звучит — кнопка показывает паузу.
  final bool playing;

  /// Текущая очередь — это поток (пауза/продолжить вместо нового запуска).
  final bool active;
  final WaveFilters filters;
  final VoidCallback onPlay;
  final VoidCallback onConfigure;

  @override
  State<_WaveHero> createState() => _WaveHeroState();
}

class _WaveHeroState extends State<_WaveHero>
    with SingleTickerProviderStateMixin {
  /// Медленный «поток»: пятна света плывут по куполу, по кромке бежит
  /// блик, вокруг кнопки дышит ореол. Период длинный, чтобы не мельтешило.
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..repeat();

  /// Купол перерисовывается не чаще 25 раз в секунду: размытые пятна —
  /// дорогая растеризация, а на медленном 16-секундном цикле разницу
  /// между 25 и 60 кадрами не видно.
  final ValueNotifier<double> _waveFrame = ValueNotifier<double>(0);
  Duration _lastWaveFrame = Duration.zero;

  @override
  void initState() {
    super.initState();
    _wave.addListener(_onWaveTick);
  }

  void _onWaveTick() {
    final elapsed = _wave.lastElapsedDuration ?? Duration.zero;
    if ((elapsed - _lastWaveFrame).inMilliseconds < 40) return;
    _lastWaveFrame = elapsed;
    _waveFrame.value = _wave.value;
  }

  @override
  void dispose() {
    _wave.removeListener(_onWaveTick);
    _wave.dispose();
    _waveFrame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5.5),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(30),
          ),
          child: const Text(
            'ДЛЯ ВАС',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
              color: Color(0xFFBDBDBD),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Мой Поток',
          style: TextStyle(
            fontSize: 31,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Бесконечный поток треков под ваш вкус',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: Color(0xFFA3A3A3)),
        ),
        const SizedBox(height: 4),
        // Купол живёт отдельным блоком и уходит за края экрана — как в макете.
        // На широком окне ограничиваем его, иначе дуга становится плоской.
        LayoutBuilder(
          builder: (context, box) {
            final domeW = math.min(box.maxWidth, 720.0);
            final domeH = domeW * 0.384;
            final playSize = (domeH * 0.51).clamp(56.0, 112.0);
            return SizedBox(
              width: domeW,
              height: domeH,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _waveFrame,
                        builder: (context, _) => CustomPaint(
                          painter: _FlowPainter(_waveFrame.value),
                        ),
                      ),
                    ),
                  ),
                  // Кнопка стоит по центру купола, как в макете: сверху и
                  // снизу остаётся примерно одинаковый зелёный «купол».
                  Positioned(
                    top: domeH * 0.43 - playSize / 2,
                    child: SpPlayButton(
                      size: playSize,
                      background: Colors.white,
                      foreground: SpColor.black,
                      loading: widget.loading,
                      playing: widget.playing,
                      onPressed: widget.onPlay,
                      tooltip: widget.playing
                          ? 'Пауза'
                          : widget.active
                          ? 'Продолжить поток'
                          : 'Включить поток',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: widget.onConfigure,
          icon: const Icon(Icons.tune_rounded, size: 16),
          label: Text(
            widget.filters.isDefault
                ? 'Настроить поток'
                : 'Настроить: ${widget.filters.summary}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: TextButton.styleFrom(
            foregroundColor: widget.filters.isDefault
                ? SpColor.textSecondary
                : SpColor.green,
            textStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            minimumSize: const Size(0, 36),
            shape: const StadiumBorder(),
          ),
        ),
      ],
    );
  }
}

/// Живой купол «Моего Потока»: по дуге бежит блик, внутри медленно плывут
/// пятна света, всплывают частицы, вокруг кнопки дышит ореол. Купол не
/// обрезан карточкой — он растворяется в фоне страницы, как в макете.
class _FlowPainter extends CustomPainter {
  const _FlowPainter(this.t);

  final double t;

  /// Точка на верхней полудуге (s = 0…1 слева направо).
  Offset _rimPoint(Offset center, double radius, double s) {
    final angle = math.pi + s * math.pi;
    return Offset(
      center.dx + radius * math.cos(angle),
      center.dy + radius * math.sin(angle),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final phase = t * math.pi * 2;
    final breathe = 0.5 + 0.5 * math.sin(phase);

    // Огромная окружность: виден только её верхний сегмент — купол.
    final radius = w * 0.50;
    final center = Offset(w / 2, radius);

    final cap = Path()
      ..moveTo(0, h)
      ..lineTo(0, radius)
      ..arcTo(
        Rect.fromCircle(center: center, radius: radius),
        math.pi,
        math.pi,
        false,
      )
      ..lineTo(w, h)
      ..close();

    canvas.save();
    canvas.clipRect(rect);

    // Мягкое свечение над кромкой: фон вокруг купола чуть зеленеет.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF2C9B60).withValues(alpha: 0.16)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.15),
    );

    // Заливка купола: тёмно-зелёная, к низу уходит в фон.
    canvas.drawPath(
      cap,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(
              const Color(0xFF18462C),
              const Color(0xFF1E5636),
              breathe * 0.7,
            )!,
            const Color(0xFF10281C),
            const Color(0xFF0B1611),
          ],
          stops: const [0.0, 0.68, 1.0],
        ).createShader(rect),
    );

    // Всё живое — только внутри купола.
    canvas.save();
    canvas.clipPath(cap);

    void blob(double cx, double cy, double r, Color color, double alpha) {
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.55),
      );
    }

    final driftA = math.sin(phase) * w * 0.15;
    final driftB = math.cos(phase * 0.8) * w * 0.11;

    // Три пятна света перетекают друг в друга: «поток» не стоит на месте.
    blob(
      w * 0.50 + driftA,
      h * 0.80,
      w * 0.34,
      const Color(0xFF3BD987),
      0.13 + 0.05 * breathe,
    );
    blob(w * 0.22 + driftB, h * 0.96, w * 0.26, const Color(0xFF23A863), 0.16);
    blob(w * 0.78 - driftB, h * 0.96, w * 0.26, const Color(0xFF2CBF74), 0.15);

    // Две тонкие волны бегут по нижней части купола.
    for (var i = 0; i < 2; i++) {
      final path = Path();
      final amp = w * 0.012 + i * 3;
      final baseY = h * (0.72 + i * 0.09);
      for (var x = 0.0; x <= w + 6; x += 6) {
        final y =
            baseY +
            math.sin(x / w * math.pi * 2 * 2.2 + phase * (1 + i * 0.4) + i) *
                amp;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0xFF9FF0C4).withValues(alpha: 0.13 - i * 0.05),
      );
    }

    // Частицы медленно всплывают из глубины купола и тают.
    for (var i = 0; i < 12; i++) {
      final seed = (i * 0.6180339887) % 1.0;
      final speed = 0.32 + (i % 4) * 0.10;
      final life = ((t * speed) + seed) % 1.0;
      final x =
          w * (0.12 + 0.76 * ((seed * 7.31) % 1.0)) + math.sin(phase + i) * 5;
      final y = h * (1.02 - 0.85 * life);
      canvas.drawCircle(
        Offset(x, y),
        1.0 + (i % 3) * 0.5,
        Paint()
          ..color = const Color(0xFFD8FBE6)
              .withValues(alpha: (1 - life) * 0.34),
      );
    }

    canvas.restore();

    // Боковые края купола растворяются в фоне страницы. Затемнение идёт
    // поверх всего блока: так вместе с куполом тает и его свечение.
    final side = w * 0.26;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, side, h),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF121212), Color(0x00121212)],
        ).createShader(Rect.fromLTWH(0, 0, side, h)),
    );
    canvas.drawRect(
      Rect.fromLTWH(w - side, 0, side, h),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0x00121212), Color(0xFF121212)],
        ).createShader(Rect.fromLTWH(w - side, 0, side, h)),
    );
    // Низ уходит в фон без резкой линии.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x00121212),
            Color(0x00121212),
            Color(0xFF121212),
            Color(0xFF121212),
          ],
          stops: [0.0, 0.52, 0.90, 1.0],
        ).createShader(rect),
    );

    // Кромка купола: светится в центре и тает к краям.
    final rim = Path()
      ..moveTo(0, radius)
      ..arcTo(
        Rect.fromCircle(center: center, radius: radius),
        math.pi,
        math.pi,
        false,
      );
    canvas.drawPath(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            const Color(0x0059E79A),
            const Color(0x8859E79A),
            const Color(0xAA6CF2AC),
            const Color(0x8859E79A),
            const Color(0x0059E79A),
          ],
          stops: const [0.06, 0.28, 0.5, 0.72, 0.94],
        ).createShader(rect),
    );

    // Бегущий по кромке блик — короткий яркий хвост. Длину хвоста считаем
    // в пикселях, чтобы на любой ширине он оставался сплошным.
    final head = (t * 1.6) % 1.0;
    final arcLen = math.pi * radius;
    const tailPx = 70.0;
    final steps = (tailPx / 2.2).round();
    for (var k = 0; k < steps; k++) {
      final s = head - (k * tailPx / steps) / arcLen;
      if (s < 0.16 || s > 0.84) continue;
      // Блик живёт только на светлой части дуги: у краёв купол уже в фоне.
      final env = math.min(1.0, math.min((s - 0.16) / 0.10, (0.84 - s) / 0.10));
      final p = _rimPoint(center, radius, s);
      canvas.drawCircle(
        p,
        1.4,
        Paint()
          ..color = const Color(0xFFA6F7CB)
              .withValues(alpha: (1 - k / steps) * 0.50 * env),
      );
    }

    // Ореол вокруг кнопки play — дышит вместе с куполом.
    final halo = w * 0.146 + 4 * breathe;
    canvas.drawCircle(
      Offset(w / 2, h * 0.43),
      halo,
      Paint()
        ..color = const Color(0xFF55E39A)
            .withValues(alpha: 0.10 + 0.04 * breathe)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, halo * 0.38),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlowPainter oldDelegate) => oldDelegate.t != t;
}
