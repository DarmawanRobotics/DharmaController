import '../../protocol/messages.dart';

/// What is left of the battery as time: the robot's own figure, else from how fast the
/// percentage falls.
class BatteryEstimate {
  /// Battery readings of the last minutes.
  final _seen = <(DateTime, double)>[];

  /// Minutes left, or null while that cannot be told. Takes every reading it is asked about
  /// into account.
  double? minutesLeft(Battery? battery) {
    final pct = battery?.percent;
    if (battery == null || pct == null) return null;
    var minutes = battery.minutes;
    final now = DateTime.now();
    _seen.add((now, pct));
    _seen.removeWhere((e) => now.difference(e.$1) > const Duration(minutes: 10));
    if (minutes == null && _seen.length > 1) {
      final (t0, p0) = _seen.first;
      final span = now.difference(t0).inSeconds / 60;
      final drop = p0 - pct;
      if (span >= 0.5 && drop > 0.02) minutes = pct / (drop / span);
    }
    if (minutes == null || !minutes.isFinite || minutes <= 0) return null;
    return minutes;
  }
}
