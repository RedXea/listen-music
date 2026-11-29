import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'artist_screen.dart';
import 'player_bar.dart';
import 'player_controller.dart';
import 'playlist_actions.dart';
import 'playlist_picker.dart';
import 'similar_screen.dart';
import 'theme.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/track_tile.dart';

/// Экран плейлиста: воспроизведение, добавление, удаление и перемещение
/// треков. Все изменения сразу уходят в API и подтягиваются обратно.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    super.key,
    required this.api,
    required this.playlist,
    required this.player,
  });

  final YmApi api;
  final YmPlaylist playlist;
  final PlayerController player;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late Future<List<YmTrack>> _future = _load();
  late YmPlaylist _playlist = widget.playlist;
  int _libraryRevision = 0;
  bool _busy = false;

  Future<List<YmTrack>> _load() => widget.api.playlistTracks(_playlist);

  @override
  void initState() {
    super.initState();
    _libraryRevision = widget.player.libraryRevision;
    widget.player.addListener(_onPlayerChanged);
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    if (_libraryRevision == widget.player.libraryRevision) {
      setState(() {});
      return;
    }
    _libraryRevision = widget.player.libraryRevision;
    setState(() {
      _future = _load();
    });
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openPlaylistActions() async {
    final result = await showPlaylistActions(
      context,
      api: widget.api,
      player: widget.player,
      playlist: _playlist,
    );
    if (!mounted) return;
    if (result.outcome == PlaylistActionOutcome.deleted) {
      Navigator.of(context).maybePop();
      return;
    }
    if (result.outcome == PlaylistActionOutcome.updated &&
        result.playlist != null) {
      setState(() => _playlist = result.playlist!);
    }
  }

  Future<void> _play(List<YmTrack> tracks, int index) async {
    if (tracks.isEmpty) return;
    await widget.player.playQueue(tracks, index);
    if (!mounted) return;
    final err = widget.player.error;
    if (err != null) _toast(err);
  }

  Future<void> _playAll(List<YmTrack> tracks, {bool shuffled = false}) async {
    if (tracks.isEmpty) return;
    final list = shuffled ? (List.of(tracks)..shuffle()) : tracks;
    await _play(list, 0);
  }

  Future<void> _showTrackActions(List<YmTrack> tracks, int index) async {
    final track = tracks[index];
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: SpColor.cardHover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: CoverArt(url: track.coverUrl('100x100'), size: 46),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.artists,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1, color: SpColor.divider),
              if (index > 0)
                ListTile(
                  leading: const Icon(
                    Icons.arrow_upward_rounded,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text('Переместить вверх'),
                  onTap: () => Navigator.of(sheetContext).pop('up'),
                ),
              if (index < tracks.length - 1)
                ListTile(
                  leading: const Icon(
                    Icons.arrow_downward_rounded,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text('Переместить вниз'),
                  onTap: () => Navigator.of(sheetContext).pop('down'),
                ),
              ListTile(
                leading: const Icon(
                  Icons.playlist_add,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Добавить в другой плейлист'),
                onTap: () => Navigator.of(sheetContext).pop('add'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.auto_awesome,
                  color: SpColor.textSecondary,
                ),
                title: const Text('Похожие треки'),
                onTap: () => Navigator.of(sheetContext).pop('similar'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Color(0xFFFF8A8A),
                ),
                title: const Text(
                  'Удалить из плейлиста',
                  style: TextStyle(color: Color(0xFFFF8A8A)),
                ),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'up':
        await _move(tracks, index, index - 1);
        break;
      case 'down':
        await _move(tracks, index, index + 1);
        break;
      case 'add':
        await showAddToPlaylist(
          context,
          api: widget.api,
          uid: widget.player.uid,
          player: widget.player,
          track: track,
        );
        break;
      case 'similar':
        await openSimilarTracks(
          context,
          api: widget.api,
          player: widget.player,
          track: track,
        );
        break;
      case 'remove':
        await _remove(tracks, index);
        break;
    }
  }

  Future<void> _move(List<YmTrack> tracks, int from, int to) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.moveTrackInPlaylist(
        widget.player.uid,
        _playlist.kind,
        from,
        to,
        tracks[from],
      );
      widget.player.bumpLibrary();
      _toast(to < from ? 'Трек перемещён выше' : 'Трек перемещён ниже');
    } catch (e) {
      await diagLog('PLAYLIST_MOVE_ERROR $e');
      _toast('Не удалось переместить трек');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(List<YmTrack> tracks, int index) async {
    if (_busy) return;
    final track = tracks[index];
    setState(() => _busy = true);
    try {
      await widget.api.removeTrackFromPlaylist(
        widget.player.uid,
        _playlist.kind,
        index,
      );
      widget.player.bumpLibrary();
      _toast('«${track.title}» удалён из плейлиста');
    } catch (e) {
      await diagLog('PLAYLIST_REMOVE_ERROR $e');
      _toast('Не удалось удалить трек');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAddTracks([List<YmTrack> existing = const []]) async {
    final added = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: SpColor.cardHover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => _AddTracksSheet(
        api: widget.api,
        uid: widget.player.uid,
        kind: _playlist.kind,
        title: _playlist.title,
        existingIds: existing.map((t) => t.trackId).toSet(),
        onAdded: widget.player.bumpLibrary,
      ),
    );
    if (added == null || added <= 0 || !mounted) return;
    _toast('Добавлено треков: $added');
  }

  void _openArtist(YmTrack track) {
    openArtist(
      context,
      api: widget.api,
      player: widget.player,
      artist: track.primaryArtist,
    );
  }

  @override
  Widget build(BuildContext context) {
    final seed = spSeedColor(_playlist.title);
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
        actions: [
          SpIconButton(
            icon: Icons.more_vert,
            tooltip: 'Управление плейлистом',
            iconSize: 22,
            onPressed: _openPlaylistActions,
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: SpColor.green,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: FutureBuilder<List<YmTrack>>(
        future: _future,
        builder: (context, snap) {
          final tracks = snap.data ?? const <YmTrack>[];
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
              RefreshIndicator(
                onRefresh: () async {
                  _reload();
                  await _future;
                },
                color: SpColor.green,
                backgroundColor: SpColor.cardHover,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(
                    top: MediaQuery.paddingOf(context).top + kToolbarHeight,
                    bottom: 28,
                  ),
                  children: [
                    _header(tracks),
                    if (loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: SpColor.green,
                          ),
                        ),
                      )
                    else if (snap.hasError)
                      _errorBlock()
                    else if (tracks.isEmpty)
                      _emptyBlock()
                    else ...[
                      _listHeader(tracks.length),
                      ...List.generate(tracks.length, (i) {
                        final t = tracks[i];
                        return TrackTile(
                          track: t,
                          isCurrent:
                              widget.player.current?.trackId == t.trackId,
                          playing: widget.player.playing,
                          leadingNumber: i + 1,
                          showCover: false,
                          onTap: () => _play(tracks, i),
                          onArtistTap: () => _openArtist(t),
                          onMore: () => _showTrackActions(tracks, i),
                        );
                      }),
                      const SizedBox(height: 18),
                      Center(
                        child: Text(
                          'Удерживайте ⋯ у трека, чтобы переместить или удалить',
                          style: TextStyle(
                            fontSize: 11,
                            color: SpColor.textMuted.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: PlayerBar(controller: widget.player),
    );
  }

  Widget _header(List<YmTrack> tracks) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 760;
    final seed = spSeedColor(_playlist.title);
    final coverSize = wide ? 210.0 : math.min(width * 0.54, 200.0);
    final count = tracks.isEmpty
        ? tracksCount(_playlist.trackCount)
        : tracksCount(tracks.length);
    final source = playlistCoverSource(
      _playlist,
      widget.player.playlistCover(_playlist),
    );
    final cover = source == null
        ? Container(
            width: coverSize,
            height: coverSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: LinearGradient(
                colors: [seed, Color.lerp(seed, Colors.black, 0.5)!],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Icon(
              Icons.queue_music,
              size: coverSize * 0.34,
              color: Colors.white,
            ),
          )
        : PlaylistCover(source: source, size: coverSize, radius: 8);

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'ПЛЕЙЛИСТ',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: Colors.white70,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _playlist.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: wide ? 40 : 28,
            fontWeight: FontWeight.bold,
            letterSpacing: -1,
            height: 1.08,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          count,
          style: const TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
        ),
        const SizedBox(height: 3),
        Text(
          [
            _playlist.visibilityPublic ? 'Публичный' : 'Приватный',
            if (_playlist.description.isNotEmpty) _playlist.description,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: SpColor.textMuted),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            SpPlayButton(
              size: 56,
              onPressed: tracks.isEmpty ? null : () => _playAll(tracks),
              tooltip: 'Слушать',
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
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () => _openAddTracks(tracks),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Добавить треки'),
              style: OutlinedButton.styleFrom(
                foregroundColor: SpColor.text,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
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
                cover,
                const SizedBox(width: 24),
                Expanded(child: info),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: cover),
                const SizedBox(height: 18),
                info,
              ],
            ),
    );
  }

  Widget _listHeader(int count) {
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
              Text(
                tracksCount(count),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: SpColor.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: SpColor.divider),
        ],
      ),
    );
  }

  Widget _emptyBlock() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        children: [
          const Icon(Icons.queue_music, size: 44, color: SpColor.textMuted),
          const SizedBox(height: 10),
          const Text(
            'В плейлисте пока нет треков',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          const Text(
            'Добавьте песни из поиска или из «Мне нравится».',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _openAddTracks(),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Добавить треки'),
          ),
        ],
      ),
    );
  }

  Widget _errorBlock() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        children: [
          const Text(
            'Не удалось загрузить плейлист.',
            textAlign: TextAlign.center,
            style: TextStyle(color: SpColor.textSecondary),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: _reload, child: const Text('Повторить')),
        ],
      ),
    );
  }
}

/// Поиск треков для добавления в плейлист. Пока строка пустая, показывает
/// «Мне нравится» — так добавить знакомые песни можно в пару касаний.
class _AddTracksSheet extends StatefulWidget {
  const _AddTracksSheet({
    required this.api,
    required this.uid,
    required this.kind,
    required this.title,
    required this.existingIds,
    required this.onAdded,
  });

  final YmApi api;
  final int uid;
  final int kind;
  final String title;
  final Set<String> existingIds;
  final VoidCallback onAdded;

  @override
  State<_AddTracksSheet> createState() => _AddTracksSheetState();
}

class _AddTracksSheetState extends State<_AddTracksSheet> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  Future<List<YmTrack>>? _future;
  final Set<String> _adding = <String>{};
  final Set<String> _added = <String>{};
  int _addedCount = 0;

  @override
  void initState() {
    super.initState();
    _added.addAll(widget.existingIds);
    _future = _find('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<List<YmTrack>> _find(String text) async {
    final q = text.trim();
    try {
      if (q.isEmpty) return await widget.api.likedTracks(widget.uid);
      return await widget.api.searchTracks(q);
    } catch (e) {
      await diagLog('PLAYLIST_SEARCH_ERROR $e');
      return const [];
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      setState(() => _future = _find(value));
    });
  }

  Future<void> _add(YmTrack track) async {
    if (_adding.contains(track.trackId) || _added.contains(track.trackId)) {
      return;
    }
    setState(() => _adding.add(track.trackId));
    try {
      await widget.api.addTrackToPlaylist(widget.uid, widget.kind, track);
      if (!mounted) return;
      setState(() {
        _added.add(track.trackId);
        _addedCount++;
      });
      widget.onAdded();
    } catch (e) {
      await diagLog('PLAYLIST_ADD_ERROR $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Не удалось добавить трек')));
    } finally {
      if (mounted) setState(() => _adding.remove(track.trackId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height = (media.size.height - media.viewInsets.bottom - 120).clamp(
      320.0,
      media.size.height * 0.88,
    );
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Добавить в «${widget.title}»',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_addedCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: SpColor.green.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '+$_addedCount',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: SpColor.green,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _query,
              autofocus: false,
              onChanged: _onQueryChanged,
              onSubmitted: (v) => setState(() => _future = _find(v)),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Поиск треков',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Очистить',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _query.clear();
                          setState(() => _future = _find(''));
                        },
                      ),
                filled: true,
                fillColor: SpColor.card,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<YmTrack>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done &&
                    !snap.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: SpColor.green),
                  );
                }
                final tracks = snap.data ?? const <YmTrack>[];
                if (tracks.isEmpty) {
                  return Center(
                    child: Text(
                      _query.text.trim().isEmpty
                          ? 'Нет любимых треков для добавления'
                          : 'Ничего не найдено',
                      style: const TextStyle(
                        fontSize: 13,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 20),
                  itemCount: tracks.length,
                  itemBuilder: (context, i) {
                    final t = tracks[i];
                    final added = _added.contains(t.trackId);
                    final adding = _adding.contains(t.trackId);
                    return ListTile(
                      leading: CoverArt(url: t.coverUrl('100x100'), size: 44),
                      title: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: Text(
                        t.artists,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: SpColor.textSecondary,
                        ),
                      ),
                      trailing: adding
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: SpColor.green,
                              ),
                            )
                          : Icon(
                              added
                                  ? Icons.check_circle
                                  : Icons.add_circle_outline,
                              color: added
                                  ? SpColor.green
                                  : SpColor.textSecondary,
                            ),
                      onTap: added ? null : () => _add(t),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
