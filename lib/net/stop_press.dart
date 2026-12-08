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
/// and what the robot answered, by explicit times. The "STOP not confirmed" banner follows it.
class StopPress {
  StopPress({required this.number, required this.source, required this.link, required this.at});

  /// The banner shows when the press is not confirmed this long after it.
  static const confirmWithin = Duration(milliseconds: 300);

  /// The press's number in this app run, from 1.
  final int number;
  final StopSource source;

  /// The link at the press.
  final LinkStatus link;

  /// When it was pressed.
  final DateTime at;

  /// The id of the press's first E1; null while none went (the link was not live).
  int? id;

  /// Its E1 reached the socket at the press.
  bool sent = false;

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
}
