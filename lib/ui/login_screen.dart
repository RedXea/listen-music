import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart' as wv;
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as wvw;

import '../core/diag.dart';
import '../core/session.dart';
import '../core/ym_auth.dart';
import 'theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onLoggedIn});

  final Future<void> Function(YmToken token) onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  DeviceCode? _code;
  String? _error;
  String? _status;
  bool _starting = true;
  bool _polling = false;
  bool _finished = false;
  bool _showEmbedded = false;
  int _secondsLeft = 0;

  Timer? _pollTimer;
  Timer? _tickTimer;

  // Windows WebView
  wvw.WebviewController? _win;
  bool _winReady = false;

  // Android WebView
  wv.WebViewController? _android;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    setState(() {
      _starting = true;
      _error = null;
      _status = 'Получаем код…';
      _code = null;
      _showEmbedded = false;
      _winReady = false;
    });
    try {
      final deviceId = await Session.deviceId();
      final code = await YmAuth.requestCode(deviceId);
      await diagLog('DEVICE_CODE ${code.userCode} url=${code.verificationUrl}');
      if (!mounted) return;
      setState(() {
        _code = code;
        _starting = false;
        _status = 'Ожидаем подтверждения…';
        _secondsLeft = code.expiresIn;
      });
      // Код сразу в буфере обмена, страница — в системном браузере:
      // не нужно искать код в приложении и вводить пароль заново.
      await _copyCode(code.userCode, silent: true);
      unawaited(_openExternal(code.verificationUrl));
      _pollTimer = Timer.periodic(
        Duration(seconds: code.interval),
        (_) => _poll(),
      );
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _secondsLeft = (_secondsLeft - 1).clamp(0, 1 << 31);
          if (_secondsLeft == 0 && _status == 'Ожидаем подтверждения…') {
            _status = 'Код истёк — получите новый.';
            _pollTimer?.cancel();
          }
        });
      });
      _poll();
    } catch (e) {
      await diagLog('DEVICE_CODE_ERROR $e');
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = '$e';
        _status = null;
      });
    }
  }

  Future<void> _copyCode(String value, {bool silent = false}) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } catch (e) {
      await diagLog('CLIPBOARD_ERROR $e');
      return;
    }
    if (silent || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Код скопирован')));
  }

  Future<void> _openExternal(String url) async {
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw StateError('No browser');
      await diagLog('DEVICE_PAGE_EXTERNAL');
    } catch (e) {
      await diagLog('DEVICE_PAGE_ERROR $e');
      await _openEmbedded(url);
    }
  }

  Future<void> _openEmbedded(String url) async {
    if (!mounted) return;
    setState(() => _showEmbedded = true);
    if (Platform.isWindows) {
      await _initWindows(url);
      return;
    }
    _android = wv.WebViewController()
      ..setJavaScriptMode(wv.JavaScriptMode.unrestricted)
      ..loadRequest(Uri.parse(url));
    if (mounted) setState(() {});
  }

  Future<void> _initWindows(String url) async {
    try {
      final c = _win ?? wvw.WebviewController();
      _win = c;
      if (!_winReady) {
        await c.initialize();
        if (!mounted) return;
        setState(() => _winReady = true);
      }
      await c.loadUrl(url);
    } catch (e) {
      await diagLog('DEVICE_WEBVIEW_ERROR $e');
      if (mounted) setState(() => _error = 'WebView: $e');
    }
  }

  Future<void> _poll() async {
    final code = _code;
    if (code == null || _polling || _finished) return;
    _polling = true;
    try {
      final token = await YmAuth.poll(code);
      if (token != null) {
        _finished = true;
        _pollTimer?.cancel();
        _tickTimer?.cancel();
        await diagLog('TOKEN_RECEIVED');
        await widget.onLoggedIn(token);
      }
    } catch (e) {
      _pollTimer?.cancel();
      _tickTimer?.cancel();
      await diagLog('POLL_ERROR $e');
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _status = null;
      });
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  Widget _webview() {
    if (Platform.isWindows) {
      if (!_winReady || _win == null) {
        return const Center(
          child: CircularProgressIndicator(color: SpColor.green),
        );
      }
      return wvw.Webview(_win!);
    }
    final a = _android;
    if (a == null) {
      return const Center(
        child: CircularProgressIndicator(color: SpColor.green),
      );
    }
    return wv.WebViewWidget(controller: a);
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Scaffold(
      backgroundColor: SpColor.black,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF10351E), Color(0xFF090B0A), SpColor.black],
                  stops: [0, 0.45, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 860;
                final pad = wide ? 40.0 : 20.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(pad, 22, pad, 32),
                      children: [
                        _brandRow(),
                        SizedBox(height: wide ? 46 : 30),
                        _hero(wide),
                        SizedBox(height: wide ? 30 : 22),
                        if (code == null) _statusCard() else _codeCard(code),
                        if (_showEmbedded) ...[
                          const SizedBox(height: 18),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: SizedBox(
                              height: wide ? 520 : 420,
                              child: _webview(),
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        const Center(
                          child: Text(
                            'Вход только через официальный Яндекс ID.\n'
                            'Пароль вводится на стороне Яндекса и не хранится в приложении.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.4,
                              color: SpColor.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandRow() {
    return Row(
      children: [
        const _LoginMark(),
        const SizedBox(width: 10),
        const Text(
          'Listen Music',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 13,
                color: SpColor.green,
              ),
              SizedBox(width: 5),
              Text(
                'Яндекс ID',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: SpColor.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hero(bool wide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Вход в Listen Music',
          style: TextStyle(
            fontSize: wide ? 40 : 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Подключите Яндекс ID по коду. Это быстрее пароля: код уже '
          'скопирован, а страница входа откроется в браузере.',
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: SpColor.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _statusCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: SpColor.card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_starting) ...[
            const LinearProgressIndicator(color: SpColor.green),
            const SizedBox(height: 16),
            const Text(
              'Получаем код для входа…',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ] else if (_error != null) ...[
            Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFFF8A8A),
                  size: 22,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Не удалось получить код',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: SpColor.textSecondary,
              ),
            ),
          ],
          if (!_starting) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _start,
              style: _primaryButtonStyle,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Попробовать снова'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _codeCard(DeviceCode code) {
    final expired = _secondsLeft == 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: SpColor.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: expired ? const Color(0xFFFF8A8A) : SpColor.green,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _status ?? 'Ожидаем подтверждения…',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SpColor.textSecondary,
                  ),
                ),
              ),
              if (!expired)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_secondsLeft ~/ 60}:'
                    '${(_secondsLeft % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: SpColor.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'КОД ДЛЯ ВХОДА',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: SpColor.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  code.userCode,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 7,
                    height: 1.05,
                    color: SpColor.green,
                  ),
                ),
              ),
              SpIconButton(
                icon: Icons.copy_rounded,
                tooltip: 'Скопировать код',
                iconSize: 20,
                onPressed: () => _copyCode(code.userCode),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _openExternal(code.verificationUrl),
              style: _primaryButtonStyle,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Открыть страницу Яндекс ID'),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Откроется браузер. Вставьте код и подтвердите вход — '
            'приложение автоматически завершит авторизацию.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: SpColor.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline_rounded,
                size: 15,
                color: SpColor.green,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Код уже скопирован',
                  style: TextStyle(fontSize: 11.5, color: SpColor.textMuted),
                ),
              ),
              if (!_showEmbedded && !expired)
                TextButton(
                  onPressed: () => _openEmbedded(code.verificationUrl),
                  style: TextButton.styleFrom(
                    foregroundColor: SpColor.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Открыть здесь'),
                ),
              if (expired)
                TextButton(
                  onPressed: _starting ? null : _start,
                  style: TextButton.styleFrom(
                    foregroundColor: SpColor.greenBright,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Новый код'),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: Color(0xFFFF8A8A),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

const ButtonStyle _primaryButtonStyle = ButtonStyle(
  backgroundColor: WidgetStatePropertyAll(SpColor.green),
  foregroundColor: WidgetStatePropertyAll(Colors.black),
  minimumSize: WidgetStatePropertyAll(Size(0, 46)),
  textStyle: WidgetStatePropertyAll(
    TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
  ),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
  ),
);

class _LoginMark extends StatelessWidget {
  const _LoginMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: const BoxDecoration(
        color: SpColor.green,
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.graphic_eq, size: 20, color: Colors.black),
    );
  }
}
