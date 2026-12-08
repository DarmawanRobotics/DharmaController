/// A clock that runs with the time that passes: the wall time once, when it starts, plus a
/// stopwatch from then on. Setting the wall clock (network time, or by hand) moves it neither back
/// nor forward, so the link's timing rules (the STOP resends, the keepalive, the timeouts, the
/// banner) neither stall nor fire early when that happens.
///
/// Its times are for differences. A time of day that leaves the app (the test message's clock)
/// reads the wall clock itself.
class SteadyClock {
  /// [wall] is read once, here; [elapsed] is the time since then (a stopwatch started here when
  /// not given).
  SteadyClock({DateTime Function() wall = DateTime.now, Duration Function()? elapsed})
    : _start = wall(),
      _elapsed = elapsed ?? _stopwatch();

  final DateTime _start;
  final Duration Function() _elapsed;

  /// The time now: the wall time at the start, plus the time since.
  DateTime now() => _start.add(_elapsed());

  static Duration Function() _stopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }
}
