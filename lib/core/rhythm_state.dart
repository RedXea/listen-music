/// Состояние «пульса» трека, посчитанное из реального спектра.
///
/// Значения нормализованы в 0…1. Используется и фоном плеера, и
/// полноэкранной светомузыкой, чтобы обе сцены жили в одном ритме.
class RhythmState {
  const RhythmState({
    required this.bass,
    required this.mid,
    required this.high,
    required this.level,
    required this.beat,
    required this.previousBeat,
    required this.phase,
    required this.live,
  });

  final double bass;
  final double mid;
  final double high;
  final double level;
  final double beat;
  final double previousBeat;
  final double phase;
  final bool live;
}
