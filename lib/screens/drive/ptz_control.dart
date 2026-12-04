import 'package:flutter/gestures.dart';
import 'package:gamepads/gamepads.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';

/// The pan-tilt-zoom camera's speeds: from the sticks (JOY), the gamepad's D-pad and triggers,
/// or a finger on its picture. Only a change is sent.
class PtzControl {
  PtzControl(this.s);

  final Services s;

  TeleopClient get client => s.client;

  /// The sticks move the PTZ camera (JOY), the robot stands still meanwhile.
  bool joy = false;
  (double, double, double) _sent = (0, 0, 0);

  /// The PTZ speeds a finger on its picture asks for, and where that drag started.
  (double, double, double) touch = (0, 0, 0);
  Offset? _touchFrom;

  void send((double, double, double) next) {
    if (next == _sent) return;
    _sent = next;
    client.ptz(next.$1, next.$2, next.$3);
  }

  /// The gamepad's D-pad (pan, tilt) and triggers (zoom), or null when none is held.
  (double, double, double)? fromPad() {
    final pad = s.gamepad;
    if (!pad.connected) return null;
    double on(GamepadButton b) => pad.pressed(b) ? 1 : 0;
    double trigger(GamepadAxis axis, GamepadButton button) =>
        pad.axis(axis) > 0.3 || pad.pressed(button) ? 1 : 0;
    final pan = on(GamepadButton.dpadRight) - on(GamepadButton.dpadLeft);
    final tilt = on(GamepadButton.dpadUp) - on(GamepadButton.dpadDown);
    final zoom =
        trigger(GamepadAxis.rightTrigger, GamepadButton.rightTrigger) -
        trigger(GamepadAxis.leftTrigger, GamepadButton.leftTrigger);
    return pan == 0 && tilt == 0 && zoom == 0 ? null : (pan, tilt, zoom);
  }

  void stop() {
    if (_sent == (0.0, 0.0, 0.0)) return;
    _sent = (0, 0, 0);
    client.ptz(0, 0, 0);
  }

  /// A finger on the picture: drag to pan and tilt, pinch to zoom.
  void touchStart(ScaleStartDetails d) => _touchFrom = d.localFocalPoint;

  void touchUpdate(ScaleUpdateDetails d) {
    final from = _touchFrom ?? d.localFocalPoint;
    final move = d.localFocalPoint - from;
    double speed(double v) => (v / 90).clamp(-1.0, 1.0);
    final zoom = d.pointerCount > 1 && (d.scale - 1).abs() > 0.05
        ? ((d.scale - 1) * 3).clamp(-1.0, 1.0)
        : 0.0;
    touch = zoom != 0 ? (0, 0, zoom) : (speed(move.dx), speed(-move.dy), 0);
  }

  void touchEnd(ScaleEndDetails d) {
    _touchFrom = null;
    touch = (0, 0, 0);
  }
}
