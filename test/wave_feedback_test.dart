import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/wave_feedback.dart';

void main() {
  const duration = Duration(minutes: 3);

  test('ранний уход считается skip', () {
    expect(
      waveLeaveType(played: const Duration(seconds: 10), duration: duration),
      'skip',
    );
    expect(
      waveLeaveType(played: const Duration(seconds: 60), duration: duration),
      'skip',
    );
  });

  test('прослушанный почти целиком трек считается trackFinished', () {
    expect(
      waveLeaveType(
        played: const Duration(seconds: 170),
        duration: duration,
      ),
      'trackFinished',
    );
    expect(
      waveLeaveType(played: Duration.zero, duration: duration, finished: true),
      'trackFinished',
    );
  });

  test('нулевая длительность не ломает определение', () {
    expect(
      waveLeaveType(played: Duration.zero, duration: Duration.zero),
      'skip',
    );
  });
}
