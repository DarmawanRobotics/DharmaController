import 'package:flutter/foundation.dart';

import '../../net/teleop_client.dart';
import 'drive_controller.dart';

/// The fast-pivot buttons ⟲ and ⟳ (docs/briefs/s10-static-pivot.md): while one is held the robot
/// turns in place at its full turn rate, whatever the gear. Ordinary drive commands: the robot's
/// protective field still applies. A button that is not held sends nothing. The buttons and the
/// sticks never drive together: a moved stick keeps the buttons off, a held button keeps the
/// sticks out, and after a release the sticks drive again only once they rested.
class PivotControl extends ChangeNotifier {
  PivotControl(this.c);

  final DriveController c;

  TeleopClient get client => c.client;

  /// The limits of a robot whose welcome names none (m/s, m/s, rad/s), as the sticks take them.
  static const defaultLimits = [0.5, 0.3, 1.0];

  /// The button held: 1 ⟲ (counter-clockwise), -1 ⟳ (clockwise), 0 none.
  int get held => _held;
  int _held = 0;

  /// A stick is moved now: the buttons are off.
  bool get sticksMoved => _sticksMoved;
  bool _sticksMoved = false;

  /// A button was released: the sticks wait until they rest once.
  bool sticksWait = false;

  /// The buttons show: the robot offers the fast pivot and has it on (a v2 session only).
  bool get shown => client.pivotOn;

  /// A held button may go on turning: nothing covers the screen, the robot's own charging
  /// program does not have it, and the sticks do not steer the PTZ camera.
  bool get holdable => shown && c.covers == 0 && !c.dockLocked && !c.ptz.joy;

  /// A button can be pressed now.
  bool get ready => holdable && !_sticksMoved;

  /// The turn a held button sends (rad/s, + counter-clockwise): the robot's full rate.
  double get rate => _held * (client.welcome?.limits ?? defaultLimits)[2];

  /// [direction] (1 ⟲, -1 ⟳) pressed: turns at once.
  void start(int direction) {
    if (!ready || _held == direction) return;
    _held = direction;
    client.drive(0, 0, rate);
    notifyListeners();
  }

  /// [direction] released: zero goes at once. The other button's release changes nothing.
  void end(int direction) {
    if (_held == 0 || _held != direction) return;
    _held = 0;
    sticksWait = true;
    client.drive(0, 0, 0);
    notifyListeners();
  }

  /// The drive loop's reading of the sticks, while no button is held: [moved] when any stick is
  /// off its centre. A rested stick lets the sticks drive again.
  void sticks({required bool moved}) {
    if (!moved) sticksWait = false;
    if (moved == _sticksMoved) return;
    _sticksMoved = moved;
    notifyListeners();
  }
}
