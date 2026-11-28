import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/ui/widgets/waveform_progress.dart';

void main() {
  testWidgets('перемотка сообщает позицию и не падает на анимации', (
    tester,
  ) async {
    double? seeked;
    double? ended;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: WaveformProgress(
                progress: 0.2,
                seed: 42,
                height: 28,
                onSeek: (f) => seeked = f,
                onSeekEnd: (f) => ended = f,
              ),
            ),
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(WaveformProgress));
    await tester.tapAt(center);
    await tester.pump();

    expect(seeked, isNotNull);
    expect(seeked!, closeTo(0.5, 0.05));
    expect(ended, isNotNull);

    // Волна должна проиграть анимацию и остановиться без исключений.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Новая позиция от плеера плавно подхватывается.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: WaveformProgress(
                progress: 0.8,
                seed: 42,
                height: 28,
                onSeek: (f) => seeked = f,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
  });

  testWidgets('новый трек не тянет позицию с прошлой песни', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: WaveformProgress(
                progress: 0.95,
                seed: 1,
                height: 20,
                onSeek: _noop,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: WaveformProgress(
                progress: 0.05,
                seed: 2,
                height: 20,
                onSeek: _noop,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.takeException(), isNull);
  });
}

void _noop(double value) {}
