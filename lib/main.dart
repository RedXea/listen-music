import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_fullscreen.dart';
import 'core/diag.dart';
import 'core/models.dart';
import 'core/session.dart';
import 'core/ym_api.dart';
import 'core/ym_auth.dart';
import 'ui/app_shell.dart';
import 'ui/audio_handler.dart';
import 'ui/login_screen.dart';
import 'ui/splash_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  YmAudioHandler? audioHandler;
  if (Platform.isAndroid) {
    audioHandler = await AudioService.init(
      builder: () => YmAudioHandler(),
      config: AudioServiceConfig(
        androidNotificationChannelId: 'com.ymusic.yandex_music_player.playback',
        androidNotificationChannelName: 'Listen Music',
        androidNotificationIcon: 'drawable/ic_stat_music',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: false,
      ),
    );
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (e) {
      await diagLog('AUDIO_SESSION_INIT_ERROR $e');
    }
  }
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: SpColor.black,
      systemNavigationBarDividerColor: SpColor.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  FlutterError.onError = (details) {
    diagLog('FLUTTER_ERROR ${details.exceptionAsString()}\n${details.stack}');
    FlutterError.presentError(details);
  };
  ErrorWidget.builder = (details) {
    diagLog('ERROR_WIDGET ${details.exceptionAsString()}');
    return Container(
      color: const Color(0xFF2A1114),
      padding: const EdgeInsets.all(16),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        child: Text(
          'Ошибка:\n${details.exceptionAsString()}',
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ),
    );
  };
  await AppFullscreen.initialize();
  runApp(YmApp(audioHandler: audioHandler));
}

class YmApp extends StatelessWidget {
  const YmApp({super.key, this.audioHandler});

  final YmAudioHandler? audioHandler;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Listen Music',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: SpColor.green,
              brightness: Brightness.dark,
              surface: SpColor.bg,
              onSurface: SpColor.text,
            ).copyWith(
              primary: SpColor.green,
              onPrimary: SpColor.black,
              secondary: SpColor.green,
              onSecondary: SpColor.black,
              surface: SpColor.bg,
              onSurface: SpColor.text,
            ),
        scaffoldBackgroundColor: SpColor.bg,
        canvasColor: SpColor.bg,
        dividerTheme: const DividerThemeData(
          color: SpColor.divider,
          thickness: 1,
          space: 1,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: SpColor.cardHover,
          contentTextStyle: const TextStyle(color: SpColor.text),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: SpColor.bg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          foregroundColor: SpColor.text,
        ),
        iconTheme: const IconThemeData(color: SpColor.textSecondary),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: SpColor.text),
          bodySmall: TextStyle(color: SpColor.textSecondary),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: SpColor.text,
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: SpColor.bg,
          modalBackgroundColor: SpColor.bg,
          surfaceTintColor: Colors.transparent,
          dragHandleColor: SpColor.textMuted,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: SpColor.cardHover,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: SpColor.green,
          selectionColor: Color(0x551DB954),
          selectionHandleColor: SpColor.green,
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: SpColor.green,
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: SpPageTransitionsBuilder(),
            TargetPlatform.windows: SpPageTransitionsBuilder(),
            TargetPlatform.linux: SpPageTransitionsBuilder(),
            TargetPlatform.macOS: SpPageTransitionsBuilder(),
          },
        ),
      ),
      home: StartupGate(audioHandler: audioHandler),
    );
  }
}

class StartupGate extends StatefulWidget {
  const StartupGate({super.key, this.audioHandler});

  final YmAudioHandler? audioHandler;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  YmApi? _api;
  YmAccount? _account;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final watch = Stopwatch()..start();
    await diagLog('APP_START');
    final session = await Session.load();
    if (session != null) {
      var s = session;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (s.expiresAt > 0 && now > s.expiresAt - 120) {
        final refreshed = await YmAuth.refresh(s.refreshToken);
        if (refreshed != null) {
          s = Session(
            token: refreshed.accessToken,
            refreshToken: refreshed.refreshToken,
            login: s.login,
            uid: s.uid,
            expiresAt: now + refreshed.expiresIn,
          );
          await Session.save(s);
          await diagLog('SESSION_REFRESHED');
        }
      }
      final api = YmApi(s.token);
      try {
        final account = await api.account();
        _api = api;
        _account = account;
        await diagLog('SESSION_OK ${account.login}');
      } catch (e) {
        await diagLog('SESSION_INVALID $e');
        await Session.clear();
      }
    }
    // Даём splash-анимации доиграть, даже если сессия загрузилась мгновенно.
    const minSplash = Duration(milliseconds: 1900);
    final left = minSplash - watch.elapsed;
    if (left > Duration.zero) {
      await Future<void>.delayed(left);
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _onLoggedIn(YmToken token) async {
    final api = YmApi(token.accessToken);
    final account = await api.account();
    final expiresAt =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + token.expiresIn;
    await Session.save(
      Session(
        token: token.accessToken,
        refreshToken: token.refreshToken,
        login: account.login,
        uid: account.uid,
        expiresAt: expiresAt,
      ),
    );
    await diagLog('LOGIN_OK ${account.login} uid=${account.uid}');
    if (!mounted) return;
    setState(() {
      _api = api;
      _account = account;
    });
  }

  Future<void> _logout() async {
    await Session.clear();
    if (!mounted) return;
    setState(() {
      _api = null;
      _account = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_loading) {
      child = const SplashScreen(key: ValueKey('splash'));
    } else {
      final api = _api;
      final account = _account;
      if (api == null || account == null) {
        child = LoginScreen(
          key: const ValueKey('login'),
          onLoggedIn: _onLoggedIn,
        );
      } else {
        child = AppShell(
          key: const ValueKey('shell'),
          api: api,
          account: account,
          onLogout: _logout,
          audioHandler: widget.audioHandler,
        );
      }
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 520),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: child,
    );
  }
}
