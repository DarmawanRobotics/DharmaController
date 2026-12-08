import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gamepads/gamepads.dart';

import '../app/app_settings.dart';
import 'gamepad_input.dart';
import 'skydroid_input.dart';

/// Where a drive command came from.
enum StickSource { none, skydroid, gamepad, touch, keyboard }

/// One reading of the sticks: forward (+ ahead), right (+ to the right), turn (+ clockwise), each
/// -1..1 after the dead zone; [hold] false when the gamepad's deadman is not held.
class StickReading {
  const StickReading(this.source, this.forward, this.right, this.turn, {this.hold = true});

  static const idle = StickReading(StickSource.none, 0, 0, 0);

  final StickSource source;
  final double forward;
  final double right;
  final double turn;
  final bool hold;

  double get strongest => [forward.abs(), right.abs(), turn.abs()].reduce((a, b) => a > b ? a : b);
}

/// How the sticks feel when they drive the robot: an expo curve (fine control near the centre,
/// full speed at the end), and a pure rotation while the turn stick dominates.
abstract final class StickFeel {
  /// The cubic share of the expo curve: 0 straight, 1 all cubic. Half a stick gives 31 %.
  static const expo = 0.5;

  /// While the turn dominates, a forward or sideways part below this share of the full stick is
  /// dropped: a turn in place stays a pure rotation, which the robot checks much tighter.
  static const snap = 0.15;

  /// Forward, right and turn (each -1..1, after the dead zone) as they drive.
  static (double, double, double) shape(double forward, double right, double turn) {
    if (turn.abs() > forward.abs() && turn.abs() > right.abs()) {
      if (forward.abs() < snap) forward = 0;
      if (right.abs() < snap) right = 0;
    }
    return (curve(forward), curve(right), curve(turn));
  }

  /// The expo curve: keeps the sign, 0 at 0 and 1 at 1, flatter near the centre.
  static double curve(double value) {
    final v = value.clamp(-1.0, 1.0);
    return (1 - expo) * v + expo * v * v * v;
  }
}

/// The drive sticks of the handheld chosen in the settings: the Skydroid G12's own (through its
/// SDK), a gamepad (the Retroid Pocket's controls, any Bluetooth pad), or the touch sticks on a
/// phone. A keyboard drives too (W A S D, Q E or the arrows), for a desktop or a dummy robot.
class Sticks extends ChangeNotifier {
  Sticks({required this.skydroid, required this.gamepad});

  final SkydroidInput skydroid;
  final GamepadInput gamepad;

  Offset _left = Offset.zero;
  Offset _right = Offset.zero;

  /// The touch sticks: x right +, y up +, each -1..1; zero when released.
  Offset get left => _left;
  Offset get right => _right;

  void touch({Offset? left, Offset? right}) {
    _left = left ?? _left;
    _right = right ?? _right;
    notifyListeners();
  }

  /// The touch sticks at rest, without telling anyone: a stick taken off the screen while a
  /// finger held it never reports its release.
  void rest() {
    _left = Offset.zero;
    _right = Offset.zero;
  }

  /// Keys held now as forward, right, turn right (each -1, 0 or 1); null when none is held.
  static (double, double, double)? keys() {
    final held = HardwareKeyboard.instance.logicalKeysPressed;
    if (held.isEmpty) return null;
    double axis(Set<LogicalKeyboardKey> plus, Set<LogicalKeyboardKey> minus) =>
        (held.any(plus.contains) ? 1.0 : 0.0) - (held.any(minus.contains) ? 1.0 : 0.0);
    final forward = axis(
      {LogicalKeyboardKey.keyW, LogicalKeyboardKey.arrowUp},
      {LogicalKeyboardKey.keyS, LogicalKeyboardKey.arrowDown},
    );
    final right = axis({LogicalKeyboardKey.keyD}, {LogicalKeyboardKey.keyA});
    final turn = axis(
      {LogicalKeyboardKey.keyE, LogicalKeyboardKey.arrowRight},
      {LogicalKeyboardKey.keyQ, LogicalKeyboardKey.arrowLeft},
    );
    return forward == 0 && right == 0 && turn == 0 ? null : (forward, right, turn);
  }

  /// The source that drives now for the chosen controller; none when its sticks are not there.
  StickSource source(AppSettings settings) {
    switch (settings.controller) {
      case Controller.g12:
        return skydroid.live ? StickSource.skydroid : StickSource.none;
      case Controller.retroid:
        return gamepad.connected ? StickSource.gamepad : StickSource.none;
      case Controller.phone:
        // a phone with a Bluetooth pad drives with the pad, else with the touch sticks
        return gamepad.connected && !kIsWeb && _padMoved ? StickSource.gamepad : StickSource.touch;
    }
  }

  /// The gamepad's sticks moved recently (a phone keeps its touch sticks until then).
  bool get _padMoved => gamepad.lastEvent.isNotEmpty;

  /// Something can drive.
  bool any(AppSettings settings) => source(settings) != StickSource.none;

  /// The touch sticks are on the screen.
  bool showTouch(AppSettings settings) => source(settings) == StickSource.touch;

  /// The command of the source that drives now.
  StickReading read(AppSettings settings) {
    final from = source(settings);
    if (from != StickSource.touch) rest(); // hidden touch sticks do not come back deflected
    if (from == StickSource.skydroid) {
      final map = settings.skydroidChannels;
      final invert = settings.skydroidInvert;
      return StickReading(
        StickSource.skydroid,
        GamepadInput.shaped(skydroid.axis(map[0], invert: invert[0])),
        GamepadInput.shaped(skydroid.axis(map[1], invert: invert[1])),
        GamepadInput.shaped(skydroid.axis(map[2], invert: invert[2])),
      );
    }
    if (from == StickSource.gamepad) {
      return StickReading(
        StickSource.gamepad,
        GamepadInput.shaped(gamepad.axis(GamepadAxis.leftStickY)),
        GamepadInput.shaped(gamepad.axis(GamepadAxis.leftStickX)),
        GamepadInput.shaped(gamepad.axis(GamepadAxis.rightStickX)),
        hold: !settings.deadman || gamepad.pressed(GamepadButton.rightBumper),
      );
    }
    if (from == StickSource.touch) {
      final keyed = keys();
      if (keyed != null) {
        final (forward, right, turn) = keyed;
        return StickReading(StickSource.keyboard, forward, right, turn);
      }
      return StickReading(
        StickSource.touch,
        GamepadInput.shaped(_left.dy, 0.08),
        GamepadInput.shaped(_left.dx, 0.08),
        GamepadInput.shaped(_right.dx, 0.08),
      );
    }
    return StickReading.idle;
  }
}
