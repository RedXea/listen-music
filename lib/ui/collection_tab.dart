import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'player_controller.dart';
import 'playlist_actions.dart';
import 'playlist_picker.dart';
import 'playlist_screen.dart';
import 'theme.dart';
import 'track_list_screen.dart';
import 'track_menu.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/search_cards.dart';
import 'widgets/track_tile.dart';

class CollectionTab extends StatefulWidget {
  const CollectionTab({
    super.key,
    required this.api,
    required this.account,
    required this.player,
    required this.onLogout,
    required this.onOpenProfile,
    this.refreshEpoch = 0,
  });

  final YmApi api;
  final YmAccount account;
  final PlayerController player;
  final VoidCallback onLogout;
  final VoidCallback onOpenProfile;

  /// Меняется при переключении вкладок — данные перезагружаются.
  final int refreshEpoch;

  @override
  State<CollectionTab> createState() => _CollectionTabState();
}

class _CollectionData {
  const _CollectionData(
    this.liked,
    this.playlists,
    this.likedAlbums,
    this.likedArtists,
  );

  final List<YmTrack> liked;
  final List<YmPlaylist> playlists;
  final List<YmAlbum> likedAlbums;
  final List<YmArtist> likedArtists;
}

class _CollectionTabState extends State<CollectionTab> {
  late Future<_CollectionData> _future = _load();
  int _filter = 0; // 0 — всё, 1 — плейлисты, 2 — треки
  int _libraryRevision = 0;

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

  @override
  void didUpdateWidget(CollectionTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshEpoch != widget.refreshEpoch) {
      _reload();
    }
  }

  void _onPlayerChanged() {
    if (_libraryRevision == widget.player.libraryRevision) {
      if (mounted) setState(() {});
      return;
    }
    _libraryRevision = widget.player.libraryRevision;
    _reload();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _createPlaylist() async {
    final created = await showCreatePlaylist(
      context,
      api: widget.api,
      uid: widget.account.uid,
      player: widget.player,
    );
    if (created == null || !mounted) return;
    _reload();
  }

  Future<void> _showTrackMenu(YmTrack track) async {
    await showTrackMenu(context, player: widget.player, track: track);
  }

  Future<_CollectionData> _load() async {
    List<YmTrack> liked = const [];
    List<YmPlaylist> playlists = const [];
    List<YmAlbum> albums = const [];
    List<YmArtist> artists = const [];
    try {
      liked = await widget.api.likedTracks(widget.account.uid);
    } catch (e) {
      await diagLog('COLLECTION_LIKES_ERROR $e');
    }
    try {
      playlists = await widget.api.playlists(
        widget.account.login,
        widget.account.uid,
      );
    } catch (e) {
      await diagLog('COLLECTION_PLAYLISTS_ERROR $e');
    }
    try {
      albums = await widget.api.likedAlbums(widget.account.uid);
    } catch (e) {
      await diagLog('COLLECTION_ALBUMS_ERROR $e');
    }
    try {
      artists = await widget.api.likedArtists(widget.account.uid);
    } catch (e) {
      await diagLog('COLLECTION_ARTISTS_ERROR $e');
    }
    return _CollectionData(liked, playlists, albums, artists);
  }

  Future<void> _refresh() async {
    setState(() {
      _future = _load();
    });
    await _future;
  }

  Future<void> _playLiked(List<YmTrack> liked) async {
    if (liked.isEmpty) return;
    await widget.player.playQueue(liked, 0);
    if (!mounted) return;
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
    if (mounted) _refresh();
  }

  Future<void> _openPlaylist(YmPlaylist p) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlaylistScreen(api: widget.api, playlist: p, player: widget.player),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openAlbum(YmAlbum album) async {
    await openAlbum(context, api: widget.api, player: widget.player, album: album);
    if (mounted) _refresh();
  }

  Future<void> _openArtist(YmArtist artist) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistScreen(
          api: widget.api,
          artist: artist,
          player: widget.player,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _showPlaylistActions(YmPlaylist p) async {
    final result = await showPlaylistActions(
      context,
      api: widget.api,
      player: widget.player,
      playlist: p,
    );
    if (mounted && result.outcome != PlaylistActionOutcome.canceled) {
      _reload();
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: SpColor.cardHover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Выйти из аккаунта?'),
        content: const Text(
          'Потребуется снова войти через Яндекс ID.',
          style: TextStyle(color: SpColor.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(foregroundColor: SpColor.textSecondary),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF6B6B),
            ),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (ok == true) widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        color: SpColor.green,
        backgroundColor: SpColor.cardHover,
        child: FutureBuilder<_CollectionData>(
          future: _future,
          builder: (context, snap) {
            final data = snap.data;
            return LayoutBuilder(
              builder: (context, box) {
                final pad = box.maxWidth >= 900 ? 32.0 : 16.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(pad, 18, pad, 36),
                      children: [
                        _header(data),
                        const SizedBox(height: 18),
                        _filters(),
                        const SizedBox(height: 18),
                        if (data == null)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: SpColor.green,
                              ),
                            ),
                          )
                        else ...[
                          ..._content(data),
                          const SizedBox(height: 28),
                          Center(
                            child: TextButton.icon(
                              onPressed: _confirmLogout,
                              icon: const Icon(Icons.logout, size: 18),
                              label: const Text('Выйти из аккаунта'),
                              style: TextButton.styleFrom(
                                foregroundColor: SpColor.textMuted,
                                textStyle: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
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

  Widget _header(_CollectionData? data) {
    final subtitle = data == null
        ? '@${widget.account.login}'
        : '@${widget.account.login}'
            ' · ${tracksCount(data.liked.length)}'
            ' · ${data.playlists.length} плейлистов'
            ' · ${data.likedAlbums.length} альбомов';
    return Row(
      children: [
        SpAvatar(
          name: widget.account.displayName,
          size: 44,
          tooltip: 'Профиль',
          onTap: widget.onOpenProfile,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Коллекция',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.6,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: SpColor.textSecondary,
                ),
              ),
            ],
          ),
        ),
        SpIconButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Открыть профиль',
          iconSize: 24,
          onPressed: widget.onOpenProfile,
        ),
      ],
    );
  }

  Widget _filters() {
    const labels = ['Всё', 'Плейлисты', 'Треки', 'Альбомы', 'Исполнители'];
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final selected = _filter == i;
          return ChoiceChip(
            label: Text(labels[i]),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => setState(() => _filter = i),
            backgroundColor: const Color(0xFF2A2A2A),
            selectedColor: Colors.white,
            side: BorderSide.none,
            shape: const StadiumBorder(),
            labelStyle: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.black : SpColor.text,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            visualDensity: VisualDensity.compact,
          );
        },
      ),
    );
  }

  List<Widget> _content(_CollectionData data) {
    final widgets = <Widget>[];

    // 0 — всё, 1 — плейлисты, 2 — треки, 3 — альбомы, 4 — исполнители.
    if (_filter == 0 || _filter == 2) {
      widgets.add(_likedCard(data.liked));
      widgets.add(const SizedBox(height: 22));
      if (_filter == 2) {
        if (data.liked.isEmpty) {
          widgets.add(
            _emptyCard(
              'Любимых треков пока нет',
              'Нажимайте на сердечко у трека — он появится здесь.',
            ),
          );
        } else {
          widgets.addAll([
            SpSectionHeader(
              title: 'Треки',
              actionLabel: 'Все',
              onAction: _openLiked,
            ),
            const SizedBox(height: 4),
            ...data.liked.take(50).map((t) => _likedTrackRow(t, data.liked)),
          ]);
        }
      }
    }

    if (_filter == 0 || _filter == 1) {
      widgets.add(
        SpSectionHeader(
          title: 'Плейлисты',
          actionLabel: 'Создать',
          onAction: _createPlaylist,
        ),
      );
      widgets.add(const SizedBox(height: 8));
      if (data.playlists.isEmpty) {
        widgets.add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _emptyCard(
                'Плейлистов пока нет',
                'Создайте первый плейлист — он сразу появится здесь.',
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: _createPlaylist,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Создать плейлист'),
                ),
              ),
            ],
          ),
        );
      } else {
        widgets.addAll(data.playlists.map(_playlistTile));
      }
      widgets.add(const SizedBox(height: 22));
    }

    if (_filter == 0 || _filter == 3) {
      widgets.add(
        SpSectionHeader(
          title: 'Альбомы',
          onAction: _filter == 0
              ? () => setState(() => _filter = 3)
              : null,
        ),
      );
      widgets.add(const SizedBox(height: 8));
      if (data.likedAlbums.isEmpty) {
        widgets.add(
          _emptyCard(
            'Альбомов пока нет',
            'Откройте альбом и нажмите сердечко в шапке — он появится здесь.',
          ),
        );
      } else {
        widgets.add(
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: (_filter == 0
                    ? data.likedAlbums.take(10)
                    : data.likedAlbums)
                .map(
                  (a) => AlbumCard(
                    album: a,
                    width: 160,
                    onTap: () => _openAlbum(a),
                  ),
                )
                .toList(),
          ),
        );
      }
      widgets.add(const SizedBox(height: 22));
    }

    if (_filter == 0 || _filter == 4) {
      widgets.add(
        SpSectionHeader(
          title: 'Исполнители',
          onAction: _filter == 0
              ? () => setState(() => _filter = 4)
              : null,
        ),
      );
      widgets.add(const SizedBox(height: 8));
      if (data.likedArtists.isEmpty) {
        widgets.add(
          _emptyCard(
            'Исполнителей пока нет',
            'Откройте страницу исполнителя и нажмите сердечко.',
          ),
        );
      } else {
        widgets.add(
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: (_filter == 0
                    ? data.likedArtists.take(10)
                    : data.likedArtists)
                .map(
                  (a) => ArtistCard(
                    artist: a,
                    width: 168,
                    onTap: () => _openArtist(a),
                  ),
                )
                .toList(),
          ),
        );
      }
    }

    return widgets;
  }

  Widget _likedCard(List<YmTrack> liked) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [SpColor.liked, SpColor.likedLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: InkWell(
          onTap: _openLiked,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(
                    Icons.favorite,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Мне нравится',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tracksCount(liked.length),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                SpPlayButton(
                  size: 50,
                  onPressed: liked.isEmpty ? null : () => _playLiked(liked),
                  tooltip: 'Слушать «Мне нравится»',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _likedTrackRow(YmTrack t, List<YmTrack> liked) {
    return TrackTile(
      track: t,
      isCurrent: widget.player.current?.trackId == t.trackId,
      playing: widget.player.playing,
      onTap: () => widget.player.playQueue(liked, liked.indexOf(t)),
      onArtistTap: () => openArtist(
        context,
        api: widget.api,
        player: widget.player,
        artist: t.primaryArtist,
      ),
      onMore: () => _showTrackMenu(t),
    );
  }

  Widget _playlistTile(YmPlaylist p) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => _openPlaylist(p),
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              PlaylistCover(
                source: playlistCoverSource(p, widget.player.playlistCover(p)),
                size: 56,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Плейлист · ${tracksCount(p.trackCount)}'
                      ' · ${p.visibilityPublic ? 'публичный' : 'приватный'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Управление плейлистом',
                icon: const Icon(Icons.more_vert, size: 20),
                color: SpColor.textSecondary,
                visualDensity: VisualDensity.compact,
                onPressed: () => _showPlaylistActions(p),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: SpColor.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyCard(String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(top: 4),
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
        ],
      ),
    );
  }
}
