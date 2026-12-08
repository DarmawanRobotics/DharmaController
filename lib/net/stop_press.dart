import 'link_timing.dart';
import 'teleop_client.dart' show LinkStatus;

/// What pressed STOP, for the timing log.
enum StopSource {
  /// The STOP button on the screen.
  screen,

  /// The G12's key B.
  key,

  /// A gamepad's B.
  gamepad,

  /// Space on a keyboard.
  keyboard,
}

/// One press of STOP: what pressed it, the link then, the `estop` command (E1) that went for it,
/// and what the robot answered, by explicit times. The "STOP not confirmed" banner follows it, and
/// it makes the two `[timing] estop` lines of the timing log.
class StopPress {
  StopPress({required this.number, required this.source, required this.link, required this.at});

  /// The banner shows when the press is not confirmed this long after it.
  static const confirmWithin = Duration(milliseconds: 300);

  /// The press settles when it is confirmed or released, or this long after it: then its second
  /// timing line goes out, and an event after it is not in the line.
  static const settleWithin = Duration(seconds: 2);

  /// The press's number in this app run, from 1.
  final int number;
  final StopSource source;

  /// The link at the press.
  final LinkStatus link;

  /// When it was pressed. Its times are the client's clock, steady in the app: only their
  /// differences say something, never the time of day.
  final DateTime at;

  /// The robot it was pressed for, as `host:port`. Connecting to another robot ends its banner:
  /// that robot neither heard the press nor can confirm it.
  String robot = '';

  /// The id of the press's first E1; null while none went (the link was not live).
  int? id;

  /// Its E1 reached the socket at the press.
  bool sent = false;

  /// From the press's handler to the return of the socket send of its E1, in microseconds; null
  /// when nothing could be sent at the press.
  int? toSendUs;

  /// When the robot said it runs the stop (it asked the mux to stop), when it said the stop is
  /// engaged (the positive termination), when a state showed the e-stop, and when the operator's
  /// `estop_release` was answered ok.
  DateTime? running, engaged, stopState, released;

  /// The robot's words when it ended the command negatively, e.g. "e-stop not confirmed by
  /// control/status".
  String refusal = '';

  /// The banner showed for the press.
  bool bannered = false;

  /// The robot confirmed the stop: the positive termination of the press's command, or a state
  /// with the e-stop that came after the press. "Running" is not enough: the bridge asked the mux
  /// to stop, the mux has not latched yet. (Phase 3 adds an E2 ack that echoes a token of the
  /// press.)
  bool get confirmed => engaged != null || stopState != null;

  /// The press stands: neither confirmed nor released.
  bool get open => !confirmed && released == null;

  /// Whether the banner is due at [now]: the press stands, and 300 ms have passed (half a tick
  /// early is on time: a timer may fire a millisecond early), or nothing could be sent at the
  /// press (no live link; this build has no second way to the robot).
  bool showsBanner(DateTime now) => open && (!sent || Due.at(now, at, confirmWithin));

  /// The banner shows now: it came, and nothing ended it since.
  bool get bannerUp => bannered && open;

  void markRunning(DateTime now) => running ??= now;

  void markEngaged(DateTime now) => engaged ??= now;

  void markStopState(DateTime now) => stopState ??= now;

  void markReleased(DateTime now) => released ??= now;

  /// The first timing line, at the press after its send.
  String get pressLine =>
      '[timing] estop press=$number id=${id ?? '-'} src=${source.name} link=${link.name} '
      'to_send_us=${toSendUs ?? '-'}';

  /// The second timing line, when the press settles: each time in ms from the press, `-` when the
  /// event did not come within 2 s. This build has no E2: `e2_ms` is always `-`.
  String get settleLine =>
      '[timing] estop press=$number running_ms=${_ms(running)} engaged_ms=${_ms(engaged)} '
      'state_ms=${_ms(stopState)} e2_ms=- banner=${bannered ? 1 : 0} '
      'released=${_ms(released) == '-' ? 0 : 1}';

  String _ms(DateTime? event) {
    if (event == null) return '-';
    final after = event.difference(at);
    return after > settleWithin ? '-' : '${after.inMilliseconds}';
  }
}
