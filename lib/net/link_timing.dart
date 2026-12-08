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

/// The STOP burst (E1): a zero joystick and the `estop` command at once, then both again at +5
/// and +10 ms, the same command id in a new datagram each time (v2: under a new counter).
///
/// The copies leave the tick's resends alone: those count from the first send, so they go on the
/// first tick at least 10 ms after it, then on every tick until the robot says it runs the STOP,
/// then every second until it ended. With φ the time from the press to the next tick, sends go at
/// 0, 5, 10, t1 and t1 + 20 ms, where t1 = φ when φ ≥ 10 ms and φ + 20 otherwise: five before
/// 50 ms for every phase. Copies that moved the resends' start would leave four by 40 ms.
abstract final class StopBurst {
  /// When the copies go, after the first send.
  static const copies = [Duration(milliseconds: 5), Duration(milliseconds: 10)];

  /// Whether a copy goes: not once the robot answered the command (it runs it, or it ended), nor
  /// while the link is not live. A newer STOP cancels the copies of the one before.
  static bool copy({required bool answered, required bool live}) => !answered && live;
}

/// At most one joystick per 10 ms. A gamepad reports every axis on its own and the screen calls
/// `drive()` on each report: without a limit, hundreds of joysticks a second reach the robot.
///
/// A change goes at once when the last joystick went 10 ms ago or more. Else one trailing send
/// goes when the 10 ms end, with the sticks of then: a change is late by less than 10 ms, never
/// lost. Zero goes at once: a stop is never held back.
abstract final class JoyLimit {
  /// The least time between two joysticks.
  static const every = Duration(milliseconds: 10);

  /// How long a change at [now] waits after the joystick of [lastJoy]: zero when it goes at once.
  /// [zero]: the change is to zero. After the clock jumped back it goes at once too.
  static Duration wait(DateTime now, DateTime lastJoy, {required bool zero}) {
    final since = now.difference(lastJoy);
    if (zero || since >= every || since.isNegative) return Duration.zero;
    return every - since;
  }

  /// The trailing send's timer for a [wait]: whole milliseconds, rounded up. The VM's one-shot
  /// timer keeps only the whole milliseconds of its duration, so a wait of 8.7 ms would end after
  /// 8 to 9 ms, before the 10 ms.
  static Duration forTimer(Duration wait) =>
      Duration(milliseconds: (wait.inMicroseconds + 999) ~/ 1000);
}

/// The stream selection (48) once more, while the camera frames it asks for stay away. The robot
/// never confirms a selection, and the session open asks for no camera frames (only the welcome
/// says whether WebRTC shows the camera), so the one selection after the welcome that asks for
/// them could be lost and leave the camera black for the whole session. The robot takes the same
/// selection again as nothing new.
abstract final class StreamsAgain {
  /// How long the camera frames may stay away after an ask: the slowest camera rate sends one
  /// every 0.5 s.
  static const every = Duration(seconds: 2);

  /// Whether the selection goes again at [now]: the camera frames are asked for ([camera]), the
  /// streams were last asked at [lastAsk], and the last camera frame came at [lastFrame] (null:
  /// none in this session). A clock that jumped back waits for the ask's time again.
  static bool due(
    DateTime now, {
    required bool camera,
    required DateTime lastAsk,
    DateTime? lastFrame,
  }) =>
      camera &&
      now.difference(lastAsk) >= every &&
      (lastFrame == null || now.difference(lastFrame) >= every);
}
