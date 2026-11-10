import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme.dart';

/// Экран запуска: логотип плавно появляется на тёмном фоне, пока грузится сессия.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..forward();

  late final Animation<double> _logoIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.5, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _glowIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.72, curve: Curves.easeOut),
  );

  late final Animation<double> _lineIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.12, 0.95, curve: Curves.easeInOutCubic),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logoWidth = (size.width * 0.62).clamp(180.0, 320.0);

    return Scaffold(
      backgroundColor: SpColor.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Мягкое зелёное свечение за логотипом.
          Center(
            child: FadeTransition(
              opacity: _glowIn,
              child: Container(
                width: 420,
                height: 420,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x33229451), Color(0x00229451)],
                    stops: [0, 1],
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: AnimatedBuilder(
              animation: _logoIn,
              builder: (context, child) {
                final t = _logoIn.value;
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - t)),
                    child: Transform.scale(
                      scale: 0.93 + 0.07 * t,
                      child: child,
                    ),
                  ),
                );
              },
              child: Semantics(
                label: 'Listen Music',
                image: true,
                child: SvgPicture.asset(
                  'assets/branding/listen_logo.svg',
                  width: logoWidth,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Align(
            alignment: const Alignment(0, 0.62),
            child: FadeTransition(
              opacity: _glowIn,
              child: AnimatedBuilder(
                animation: _lineIn,
                builder: (context, _) {
                  return SizedBox(
                    width: 108,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: Container(
                            height: 3,
                            color: const Color(0x1FFFFFFF),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: _lineIn.value,
                              child: Container(color: SpColor.green),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Загрузка…',
                          style: TextStyle(
                            color: SpColor.textMuted,
                            fontSize: 12,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
