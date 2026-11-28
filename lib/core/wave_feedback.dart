/// Тип события Rotor, когда пользователь уходит с трека.
///
/// Дослушанный почти до конца трек считается `trackFinished`, ранний уход —
/// `skip` с фактически прослушанным временем. Так «Моя волна» не принимает
/// каждый ручной переход за негатив.
String waveLeaveType({
  required Duration played,
  required Duration duration,
  bool finished = false,
}) {
  if (finished) return 'trackFinished';
  if (duration > Duration.zero && played >= duration * 0.9) {
    return 'trackFinished';
  }
  return 'skip';
}
