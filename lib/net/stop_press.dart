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

/// One press of STOP: what pressed it, the link then, and the `estop` command (E1) that went for
/// it.
class StopPress {
  StopPress({required this.number, required this.source, required this.link, required this.at});

  /// The press's number in this app run, from 1.
  final int number;
  final StopSource source;

  /// The link at the press.
  final LinkStatus link;

  /// When it was pressed.
  final DateTime at;

  /// The id of the press's first E1; null while none went (the link was not live).
  int? id;
}
