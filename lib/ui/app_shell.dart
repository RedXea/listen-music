import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/models.dart';
import '../core/ym_api.dart';
import 'audio_handler.dart';
import 'collection_tab.dart';
import 'home_tab.dart';
import 'player_bar.dart';
import 'player_controller.dart';
import 'profile_screen.dart';
import 'search_tab.dart';
import 'theme.dart';

/// Основная оболочка: главный экран и плеер-бар.
///
/// Отдельной боковой панели нет: поиск и профиль живут в шапке главной,
/// поэтому на широком окне контент занимает всю ширину.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.api,
    required this.account,
    required this.onLogout,
    this.audioHandler,
  });

  final YmApi api;
  final YmAccount account;
  final VoidCallback onLogout;
  final YmAudioHandler? audioHandler;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final AndroidEqualizer? _equalizer;
  late final AndroidLoudnessEnhancer? _loudnessEnhancer;
  late final PlayerController _player;

  @override
  void initState() {
    super.initState();
    _equalizer = Platform.isAndroid ? AndroidEqualizer() : null;
    _loudnessEnhancer = Platform.isAndroid ? AndroidLoudnessEnhancer() : null;
    _player = PlayerController(
      widget.api,
      uid: widget.account.uid,
      login: widget.account.login,
      equalizer: _equalizer,
      loudnessEnhancer: _loudnessEnhancer,
    );
    widget.audioHandler?.attach(_player);
    _player.loadLikes();
    unawaited(_player.history.ensureLoaded());
  }

  Future<void> _logout() async {
    await _player.history.clear();
    await _player.stats.clear();
    widget.onLogout();
  }

  @override
  void dispose() {
    widget.audioHandler?.detach(_player);
    _player.dispose();
    super.dispose();
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          api: widget.api,
          account: widget.account,
          player: _player,
          onLogout: _logout,
        ),
      ),
    );
  }

  Future<void> _openSearch() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => Scaffold(
          backgroundColor: SpColor.bg,
          body: SearchTab(
            api: widget.api,
            player: _player,
            onClose: () => Navigator.of(routeContext).maybePop(),
          ),
          bottomNavigationBar: PlayerBar(controller: _player),
        ),
      ),
    );
  }

  Future<void> _openCollection() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => Scaffold(
          backgroundColor: SpColor.bg,
          body: CollectionTab(
            api: widget.api,
            account: widget.account,
            player: _player,
            onLogout: _logout,
            onOpenProfile: _openProfile,
          ),
          bottomNavigationBar: PlayerBar(controller: _player),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SpColor.bg,
      body: HomeTab(
        api: widget.api,
        account: widget.account,
        player: _player,
        onOpenSearch: _openSearch,
        onOpenCollection: _openCollection,
        onOpenProfile: _openProfile,
      ),
      bottomNavigationBar: PlayerBar(controller: _player),
    );
  }
}
