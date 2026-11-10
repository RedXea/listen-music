import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'artist_screen.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_menu.dart';
import 'widgets/track_tile.dart';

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
    _Genre('Метал', Color(0xFF503750)),
    _Genre('Lo-Fi', Color(0xFF148A08)),
    _Genre('R&B', Color(0xFFA56752)),
    _Genre('Шансон', Color(0xFF7358FF)),
    _Genre('Саундтреки', Color(0xFF0D73EC)),
  ];

  final TextEditingController _text = TextEditingController();
  Future<List<YmTrack>>? _future;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
  }

  void _onPlayerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _run(String query) async {
    final text = query.trim();
    await diagLog('SEARCH_RUN "$text"');
    if (text.isEmpty) {
      setState(() => _future = null);
      return;
    }
    final future = widget.api.searchTracks(text);
    setState(() {
      _future = future;
    });
    try {
      final result = await future;
      await diagLog('SEARCH_OK "$text" ${result.length}');
    } catch (e) {
      await diagLog('SEARCH_ERROR "$text" $e');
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
                child: _future == null ? _startScreen(pad) : _results(pad),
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
        if (v.trim().isEmpty) _run('');
      },
      cursorColor: SpColor.green,
      style: const TextStyle(fontSize: 15, color: SpColor.text),
      decoration: InputDecoration(
        hintText: 'Что хочешь послушать?',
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
                'Найдите исполнителя или трек — музыку можно слушать сразу.',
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
    return FutureBuilder<List<YmTrack>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: SpColor.green),
          );
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Не удалось выполнить поиск.\n${snap.error}',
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
        final results = snap.data ?? const <YmTrack>[];
        if (results.isEmpty) {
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
                  'Попробуйте другой запрос',
                  style: TextStyle(fontSize: 12.5, color: SpColor.textMuted),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.only(top: 6, bottom: 24),
          itemCount: results.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: EdgeInsets.fromLTRB(pad, 4, pad, 8),
                child: Row(
                  children: [
                    const Text(
                      'Треки',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${results.length}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: SpColor.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            }
            final t = results[i - 1];
            return TrackTile(
              track: t,
              isCurrent: widget.player.current?.trackId == t.trackId,
              playing: widget.player.playing,
              onTap: () => _play(results, i - 1),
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
        );
      },
    );
  }
}

class _Genre {
  const _Genre(this.label, this.color);

  final String label;
  final Color color;
}
