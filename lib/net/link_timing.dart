/// When the link sends what, as rules of explicit times: the client asks them with the time now
/// and wires them to its timers; the tests drive them with the times they choose.
library;

/// What goes out again on the link's 20 ms tick: the joystick while driving, a STOP the robot
/// has not answered, and the other commands.
///
/// Half a tick early counts as on time. The periodic timer fires a little early or late, so a rule
/// that waited for the whole period would skip a tick now and then: the joystick went at about
/// 30 Hz instead of 50.
abstract final class Due {
  /// The link's periodic timer.
  static const tick = Duration(milliseconds: 20);

  /// The joystick while driving: on every tick.
  static const joyEvery = Duration(milliseconds: 20);

  /// A STOP the robot has not answered: on every tick, ahead of any other command.
  static const estopEvery = Duration(milliseconds: 20);

  /// Any other command the robot has not answered.
  static const commandEvery = Duration(milliseconds: 250);

  /// A command the robot runs (it said so, and not yet how it ended).
  static const runningEvery = Duration(seconds: 1);

  /// Whether something last sent at [last] and repeated every [every] goes out at [now].
  static bool at(DateTime now, DateTime last, Duration every) =>
      now.difference(last) >= every - tick ~/ 2;

  /// The joystick's repeat while driving; [lastJoy]: the last joystick of any kind.
  static bool joy(DateTime now, DateTime lastJoy) => at(now, lastJoy, joyEvery);

  /// A command the robot has not answered, last sent at [lastSent]; [running]: the robot said
  /// it runs it.
  static bool command(
    DateTime now,
    DateTime lastSent, {
    required bool estop,
    required bool running,
  }) => at(now, lastSent, running ? runningEvery : (estop ? estopEvery : commandEvery));
}
