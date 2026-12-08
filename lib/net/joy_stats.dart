import 'dart:typed_data';

/// The joystick's cadence for the timing log, every 10 s:
///
/// ```text
/// [timing] joy 10s sent=<n> hz=<x.x> gap_ms_p50=<x.x> gap_ms_p95=<x.x> gap_ms_max=<x.x>
/// ```
///
/// Each joystick only writes its gap since the one before into a buffer made once; the sorting
/// and the percentiles wait for the summary. The percentiles are those of the robot test T5:
/// with the gaps sorted, p50 is the gap at n / 2 and p95 the one at n * 0.95, rounded down.
class JoyStats {
  JoyStats({int room = 2048}) : _gaps = Int32List(room);

  /// The summary covers this much from the window's first joystick.
  static const window = Duration(seconds: 10);

  /// The gaps of the window, in microseconds: room for 10 s at the 10 ms limit and more. Gaps
  /// past the room count in `sent`, not in the percentiles.
  final Int32List _gaps;
  int _kept = 0;
  int _sent = 0;

  /// The window's first joystick; null before it.
  DateTime? _from;

  /// The joystick before; null after a rest, so no gap spans it.
  DateTime? _last;

  /// A joystick went at [now].
  void add(DateTime now) {
    final last = _last;
    if (last != null && _kept < _gaps.length) {
      _gaps[_kept++] = now.difference(last).inMicroseconds.clamp(0, 0x7fffffff);
    }
    _last = now;
    _from ??= now;
    _sent++;
  }

  /// The joystick stops on purpose (not driving, or the link is not up): no gap spans the pause.
  void rest() => _last = null;

  /// The link was left: the window starts again, and no gap spans the time away.
  void reset() {
    _kept = _sent = 0;
    _from = _last = null;
  }

  /// The summary when the window is over at [now]; null before. A new window starts with the
  /// next joystick. No line when the window had no gap (a single joystick).
  String? summary(DateTime now) {
    final from = _from;
    if (from == null || now.difference(from) < window) return null;
    final gaps = Int32List.sublistView(_gaps, 0, _kept)..sort();
    final sent = _sent;
    final seconds = now.difference(from).inMicroseconds / 1e6;
    _kept = _sent = 0;
    _from = null;
    if (gaps.isEmpty) return null;
    String ms(int i) => (gaps[i.clamp(0, gaps.length - 1)] / 1000).toStringAsFixed(1);
    return '[timing] joy 10s sent=$sent hz=${(sent / seconds).toStringAsFixed(1)} '
        'gap_ms_p50=${ms(gaps.length ~/ 2)} gap_ms_p95=${ms((gaps.length * 0.95).floor())} '
        'gap_ms_max=${ms(gaps.length - 1)}';
  }
}
