import 'dart:io';

import 'package:flutter/material.dart';

import '../core/diag.dart';
import '../core/genres.dart';
import '../core/models.dart';
import '../core/ym_api.dart';
import 'equalizer_sheet.dart';
import 'player_controller.dart';
import 'stats_screen.dart';
import 'theme.dart';
import 'track_list_screen.dart';

/// Профиль слушателя: аватар, статистика, быстрые действия и выход.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.api,
    required this.account,
    required this.player,
    required this.onLogout,
  });

  final YmApi api;
  final YmAccount account;
  final PlayerController player;
  final VoidCallback onLogout;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileData {
  const _ProfileData(this.liked, this.playlists);

  final List<YmTrack> liked;
  final List<YmPlaylist> playlists;
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late Future<_ProfileData> _future = _load();
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..forward();

  int _libraryRevision = 0;

  @override
  void initState() {
    super.initState();
    _libraryRevision = widget.player.libraryRevision;
    widget.player.addListener(_onPlayerChanged);
    widget.player.stats.addListener(_onStatsChanged);
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    widget.player.stats.removeListener(_onStatsChanged);
    _intro.dispose();
    super.dispose();
  }

  void _onStatsChanged() {
    if (mounted) setState(() {});
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    if (_libraryRevision == widget.player.libraryRevision) return;
    _libraryRevision = widget.player.libraryRevision;
    setState(() => _future = _load());
  }

  Future<_ProfileData> _load() async {
    List<YmTrack> liked = const [];
    List<YmPlaylist> playlists = const [];
    try {
      liked = await widget.api.likedTracks(widget.account.uid);
    } catch (e) {
      await diagLog('PROFILE_LIKES_ERROR $e');
    }
    try {
      playlists = await widget.api.playlists(
        widget.account.login,
        widget.account.uid,
      );
    } catch (e) {
      await diagLog('PROFILE_PLAYLISTS_ERROR $e');
    }
    return _ProfileData(liked, playlists);
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future;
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
    if (mounted) _reload();
  }

  Future<void> _startWave() async {
    await widget.player.playWave();
    if (!mounted) return;
    final err = widget.player.error;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(err ?? 'Мой поток включён')));
    if (err == null) Navigator.of(context).pop();
  }

  Future<void> _openStats() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StatsScreen(
          api: widget.api,
          player: widget.player,
          account: widget.account,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _openEqualizer() {
    if (!Platform.isAndroid || widget.player.equalizer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Эквалайзер доступен на Android')),
      );
      return;
    }
    showEqualizer(context, widget.player);
  }

  Future<void> _openAbout() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: SpColor.cardHover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: SpColor.green,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.graphic_eq,
                size: 20,
                color: Colors.black,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Listen Music'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Приложение в разработке',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 10),
            Text(
              'Автор: mellroot',
              style: TextStyle(fontSize: 13, color: SpColor.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: SpColor.cardHover,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Выйти из аккаунта?'),
        content: const Text(
          'Потребуется снова войти по Яндекс ID.',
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
              foregroundColor: const Color(0xFFFF6B6B),
            ),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).pop();
    widget.onLogout();
  }

  Widget _enter(Widget child, double start) {
    final animation = CurvedAnimation(
      parent: _intro,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.05),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final seed = spSeedColor(widget.account.login);
    return Scaffold(
      backgroundColor: SpColor.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    seed.withValues(alpha: 0.55),
                    SpColor.bg,
                    SpColor.bg,
                  ],
                  stops: const [0, 0.52, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: FutureBuilder<_ProfileData>(
              future: _future,
              builder: (context, snap) {
                final data = snap.data;
                return RefreshIndicator(
                  onRefresh: _reload,
                  color: SpColor.green,
                  backgroundColor: SpColor.cardHover,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                    children: [
                      _topBar(),
                      const SizedBox(height: 10),
                      _enter(_hero(), 0),
                      const SizedBox(height: 24),
                      _enter(_stats(data), 0.18),
                      const SizedBox(height: 14),
                      _enter(_tasteCard(data), 0.26),
                      const SizedBox(height: 26),
                      _enter(_actions(data), 0.32),
                      const SizedBox(height: 18),
                      _enter(_accountCard(), 0.42),
                      const SizedBox(height: 18),
                      _enter(_logoutButton(), 0.46),
                      const SizedBox(height: 20),
                      _enter(
                        const Center(
                          child: Text(
                            'Listen Music · mellroot',
                            style: TextStyle(
                              fontSize: 11,
                              color: SpColor.textMuted,
                            ),
                          ),
                        ),
                        0.5,
                      ),
                    ],
                  ),
                );
              },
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
          'ЛИЧНЫЙ КАБИНЕТ',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
            color: SpColor.textSecondary,
          ),
        ),
        const Spacer(),
        const SizedBox(width: 44),
      ],
    );
  }

  Widget _hero() {
    final account = widget.account;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: SpColor.green.withValues(alpha: 0.55),
              width: 2,
            ),
          ),
          child: SpAvatar(name: account.displayName, size: 104),
        ),
        const SizedBox(height: 16),
        Text(
          account.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.7,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          RegExp(r'\p{L}', unicode: true).hasMatch(account.displayName)
              ? '@${account.login}'
              : account.displayName,
          style: const TextStyle(fontSize: 13, color: SpColor.textSecondary),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text(
            'СЛУШАТЕЛЬ',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: SpColor.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _stats(_ProfileData? data) {
    final summary = widget.player.stats.summary();
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: Icons.favorite,
            color: SpColor.likedLight,
            value: data == null ? '—' : '${data.liked.length}',
            label: 'лайков',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.queue_music,
            color: SpColor.green,
            value: data == null ? '—' : '${data.playlists.length}',
            label: 'плейлистов',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.schedule,
            color: const Color(0xFF7CB8FF),
            value: summary.isEmpty ? '—' : fmtListeningShort(summary.totalTime),
            label: 'прослушано',
          ),
        ),
      ],
    );
  }

  Widget _tasteCard(_ProfileData? data) {
    final stats = widget.player.stats;
    final all = stats.summary();
    final week = stats.summary(window: const Duration(days: 7));
    final liked = data?.liked ?? const <YmTrack>[];
    final topGenre = all.topGenre?.label ?? _topLikedGenre(liked);
    final topArtist = all.topArtist?.name;
    final subtitle = all.isEmpty
        ? 'Жанры и исполнители появятся, когда вы послушаете музыку'
        : [?topGenre, ?topArtist].join(' · ');
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              SpColor.green.withValues(alpha: 0.20),
              SpColor.card,
              SpColor.card,
            ],
          ),
        ),
        child: InkWell(
          onTap: _openStats,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.09),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.insights_rounded,
                        size: 20,
                        color: SpColor.greenBright,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Статистика прослушивания',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: SpColor.textSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: SpColor.textMuted,
                    ),
                  ],
                ),
                if (!all.isEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _TasteMetric(
                        label: 'За неделю',
                        value: fmtListeningShort(week.totalTime),
                      ),
                      const SizedBox(width: 20),
                      _TasteMetric(
                        label: 'Всего',
                        value: fmtListeningShort(all.totalTime),
                      ),
                      const SizedBox(width: 20),
                      _TasteMetric(
                        label: 'Треков',
                        value: '${all.uniqueTracks}',
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _topLikedGenre(List<YmTrack> liked) {
    if (liked.isEmpty) return null;
    final counts = <String, int>{};
    for (final track in liked) {
      final key = track.genre == null || track.genre!.isEmpty
          ? 'other'
          : track.genre!;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return Genres.label(best.key);
  }

  Widget _actions(_ProfileData? data) {
    final liked = data?.liked ?? const <YmTrack>[];
    return Column(
      children: [
        _sectionLabel('МУЗЫКА'),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.favorite,
          tint: SpColor.likedLight,
          title: 'Мне нравится',
          subtitle: data == null ? 'Загрузка…' : tracksCount(liked.length),
          onTap: _openLiked,
        ),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.waves,
          tint: SpColor.green,
          title: 'Мой поток',
          subtitle: 'Бесконечная подборка под ваш вкус',
          onTap: _startWave,
        ),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.insights_rounded,
          tint: SpColor.greenBright,
          title: 'Статистика прослушивания',
          subtitle: 'Жанры, исполнители и время',
          onTap: _openStats,
        ),
        const SizedBox(height: 22),
        _sectionLabel('НАСТРОЙКИ'),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.equalizer,
          tint: const Color(0xFFFFC857),
          title: 'Эквалайзер',
          subtitle: Platform.isAndroid
              ? 'Профили, полосы частот и Bass Boost'
              : 'Доступен на Android',
          onTap: _openEqualizer,
        ),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.info_outline,
          tint: const Color(0xFF9AA7FF),
          title: 'О приложении',
          subtitle: 'в разработке · mellroot',
          onTap: _openAbout,
        ),
      ],
    );
  }

  Widget _sectionLabel(String text) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: SpColor.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _accountCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: SpColor.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  size: 19,
                  color: SpColor.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Аккаунт',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
              const Text(
                'Яндекс ID',
                style: TextStyle(fontSize: 10.5, color: SpColor.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoRow(label: 'Логин', value: '@${widget.account.login}'),
          const SizedBox(height: 7),
          _InfoRow(label: 'ID', value: '${widget.account.uid}'),
          const SizedBox(height: 12),
          const Text(
            'История прослушиваний и статистика хранятся только на этом '
            'устройстве.',
            style: TextStyle(
              fontSize: 11,
              color: SpColor.textMuted,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _logoutButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _confirmLogout,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFFF8A8A),
          side: BorderSide(
            color: const Color(0xFFFF8A8A).withValues(alpha: 0.35),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        icon: const Icon(Icons.logout, size: 18),
        label: const Text('Выйти из аккаунта'),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.25),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                key: ValueKey(value),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.3,
                ),
              ),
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

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpColor.card,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: tint),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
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
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: SpColor.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Небольшой показатель в карточке статистики: значение и подпись.
class _TasteMetric extends StatelessWidget {
  const _TasteMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: SpColor.textMuted),
        ),
      ],
    );
  }
}

/// Строка «подпись — значение» в карточке аккаунта.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, color: SpColor.textSecondary),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
