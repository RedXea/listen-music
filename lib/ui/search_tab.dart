import 'dart:async';

import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_menu.dart';
import 'widgets/search_cards.dart';
import 'widgets/track_tile.dart';

/// Поиск по названию трека или исполнителю с полноценными разделами:
/// исполнители, альбомы и треки. Альбом открывается полным треклистом.
class SearchTab extends StatefulWidget {
  const SearchTab({
    super.key,
    required this.api,
    required this.player,
    this.onClose,
  });

  final YmApi api;
  final PlayerController player;

  /// Если экран открыт как отдельная страница — кнопка «назад».
  final VoidCallback? onClose;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  static const _genres = <_Genre>[
    _Genre('Поп', Color(0xFF8D67AB)),
    _Genre('Рок', Color(0xFFE8115B)),
    _Genre('Хип-хоп', Color(0xFFBA5D07)),
    _Genre('Электроника', Color(0xFF1E3264)),
    _Genre('Инди', Color(0xFF608108)),
    _Genre('Джаз', Color(0xFF777777)),
    _Genre('Классика', Color(0xFF477D95)),
    _Genre('Металл', Color(0xFF503750)),
    _Genre('Lo-Fi', Color(0xFF148A08)),
    _Genre('R&B', Color(0xFFA56752)),
    _Genre('Шансон', Color(0xFF7358FF)),
    _Genre('Саундтреки', Color(0xFF0D73EC)),
  ];

  final TextEditingController _text = TextEditingController();
  Timer? _debounce;

  /// Активный запрос: ответ от старого запроса не должен затирать новый.
  String _query = '';
  YmSearchResults? _data;
  bool _searched = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
  }

  void _onPlayerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _run(String query) async {
    _debounce?.cancel();
    final text = query.trim();
    if (text.isEmpty) {
      if (!mounted) return;
      setState(() {
        _searched = false;
        _query = '';
        _data = null;
        _error = null;
        _loading = false;
      });
      return;
    }

    _query = text;
    await diagLog('SEARCH_RUN "$text"');
    if (mounted) {
      setState(() {
        _searched = true;
        _loading = true;
        _error = null;
        _data = null;
      });
    }
    try {
      final results = await widget.api.searchAll(text);
      await diagLog(
        'SEARCH_OK "$text" tracks=${results.tracks.length} '
        'artists=${results.artists.length} albums=${results.albums.length}',
      );
      if (!mounted || _query != text) return;
      setState(() {
        _data = results;
        _page = 0;
        _loading = false;
      });
    } catch (e) {
      await diagLog('SEARCH_ERROR "$text" $e');
      if (!mounted || _query != text) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// Догружает следующую страницу всех трёх разделов сразу.
  Future<void> _loadMore() async {
    if (_loadingMore || _data == null || _query.isEmpty) return;
    final query = _query;
    final next = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.api.searchAll(query, page: next);
      if (!mounted || _query != query || _data == null) return;
      setState(() {
        _data = _data!.merge(page);
        _page = next;
      });
    } catch (e) {
      await diagLog('SEARCH_MORE_ERROR "$query" $e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _play(List<YmTrack> tracks, int index) async {
    await widget.player.playQueue(tracks, index);
    if (!mounted) return;
    final err = widget.player.error;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  void _searchGenre(_Genre g) {
    _text.text = g.label;
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _run(g.label);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.player.removeListener(_onPlayerChanged);
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final pad = box.maxWidth >= 900 ? 32.0 : 16.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.onClose == null ? pad : pad - 8,
                  18,
                  pad,
                  0,
                ),
                child: Row(
                  children: [
                    if (widget.onClose != null) ...[
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: widget.onClose,
                        iconSize: 24,
                        color: SpColor.text,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 2),
                    ],
                    const Text(
                      'Поиск',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.6,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 8),
                child: _searchField(),
              ),
              Expanded(
                child: _searched ? _results(pad) : _startScreen(pad),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _text,
      textInputAction: TextInputAction.search,
      onSubmitted: _run,
      onChanged: (v) {
        setState(() {});
        _debounce?.cancel();
        if (v.trim().isEmpty) {
          _run('');
          return;
        }
        _debounce = Timer(const Duration(milliseconds: 350), () => _run(v));
      },
      cursorColor: SpColor.green,
      style: const TextStyle(fontSize: 15, color: SpColor.text),
      decoration: InputDecoration(
        hintText: 'Трек или исполнитель',
        hintStyle: const TextStyle(color: SpColor.textMuted, fontSize: 15),
        prefixIcon: const Icon(
          Icons.search,
          color: SpColor.textSecondary,
          size: 23,
        ),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Очистить',
                icon: const Icon(
                  Icons.close,
                  size: 19,
                  color: SpColor.textSecondary,
                ),
                onPressed: () {
                  _text.clear();
                  _run('');
                },
              ),
        filled: true,
        fillColor: const Color(0xFF242424),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _startScreen(double pad) {
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, 12, pad, 28),
      children: [
        const SpSectionHeader(title: 'Обзор жанров'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth >= 900
                ? 4
                : box.maxWidth >= 560
                ? 3
                : 2;
            const gap = 10.0;
            final width = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final g in _genres)
                  SizedBox(width: width, height: 92, child: _genreTile(g)),
              ],
            );
          },
        ),
        const SizedBox(height: 28),
        const Row(
          children: [
            Icon(
              Icons.tips_and_updates_outlined,
              size: 17,
              color: SpColor.textMuted,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Найдите исполнителя или трек — альбомы и песни откроются целиком.',
                style: TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _genreTile(_Genre g) {
    return Material(
      color: g.color,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _searchGenre(g),
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Stack(
          children: [
            Positioned(
              right: -12,
              bottom: -14,
              child: Transform.rotate(
                angle: 0.5,
                child: Icon(
                  Icons.music_note,
                  size: 62,
                  color: Colors.black.withValues(alpha: 0.18),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.topLeft,
                child: Text(
                  g.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results(double pad) {
    if (_loading && _data == null) {
      return const Center(
        child: CircularProgressIndicator(color: SpColor.green),
      );
    }
    if (_error != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Не удалось выполнить поиск.\n$_error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: SpColor.textSecondary),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _run(_text.text),
                child: const Text('Повторить'),
              ),
            ],
          ),
        ),
      );
    }
    final data = _data;
    if (data == null || data.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 44, color: SpColor.textMuted),
            SizedBox(height: 12),
            Text(
              'Ничего не найдено',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: SpColor.textSecondary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Попробуйте другое название или имя',
              style: TextStyle(fontSize: 12.5, color: SpColor.textMuted),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (data.artists.isNotEmpty) ..._artistSection(data, pad),
        if (data.albums.isNotEmpty) ..._albumSection(data, pad),
        if (data.tracks.isNotEmpty) ..._trackSection(data, pad),
      ],
    );
  }

  List<Widget> _artistSection(YmSearchResults data, double pad) {
    return [
      _sectionTitle('Исполнители', data.artistsTotal, pad),
      SizedBox(
        height: 166,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pad),
          itemCount: data.artists.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final artist = data.artists[i];
            return ArtistCard(
              artist: artist,
              onTap: () => openArtist(
                context,
                api: widget.api,
                player: widget.player,
                artist: artist,
              ),
            );
          },
        ),
      ),
      if (data.artistsTotal > data.artists.length)
        _moreButton('исполнителей', pad),
    ];
  }

  List<Widget> _albumSection(YmSearchResults data, double pad) {
    return [
      _sectionTitle('Альбомы', data.albumsTotal, pad),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        child: LayoutBuilder(
          builder: (context, box) {
            const gap = 12.0;
            const minWidth = 148.0;
            final cols = ((box.maxWidth + gap) / (minWidth + gap))
                .floor()
                .clamp(1, 6);
            final width = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final album in data.albums)
                  AlbumCard(
                    album: album,
                    width: width,
                    onTap: () => openAlbum(
                      context,
                      api: widget.api,
                      player: widget.player,
                      album: album,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      if (data.albumsTotal > data.albums.length) _moreButton('альбомов', pad),
    ];
  }

  List<Widget> _trackSection(YmSearchResults data, double pad) {
    return [
      _sectionTitle('Треки', data.tracksTotal, pad),
      for (var i = 0; i < data.tracks.length; i++)
        TrackTile(
          track: data.tracks[i],
          isCurrent: widget.player.current?.trackId == data.tracks[i].trackId,
          playing: widget.player.playing,
          onTap: () => _play(data.tracks, i),
          onArtistTap: () => openArtist(
            context,
            api: widget.api,
            player: widget.player,
            artist: data.tracks[i].primaryArtist,
          ),
          onMore: () => showTrackMenu(
            context,
            player: widget.player,
            track: data.tracks[i],
          ),
        ),
      if (data.tracksTotal > data.tracks.length) _moreButton('треков', pad),
    ];
  }

  Widget _sectionTitle(String title, int count, double pad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 14, pad, 10),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 12.5,
              color: SpColor.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _moreButton(String label, double pad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _loadingMore ? null : _loadMore,
          icon: _loadingMore
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: SpColor.green,
                  ),
                )
              : const Icon(Icons.expand_more, size: 18),
          label: Text('Показать ещё $label'),
        ),
      ),
    );
  }
}

class _Genre {
  const _Genre(this.label, this.color);

  final String label;
  final Color color;
}
