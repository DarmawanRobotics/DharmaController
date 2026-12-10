import 'dart:async';

import 'package:flutter/services.dart';
import 'package:gamepads/gamepads.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../app/services.dart';
import '../../input/skydroid_input.dart';
import '../../input/sticks.dart';
import '../../net/teleop_client.dart';
import '../../theme/theme.dart';
import '../../widgets/toast.dart';
import 'drive_controller.dart';
import 'pivot_control.dart';

/// What the sticks, buttons and keys do while driving: each stick event drives the robot (or its
/// PTZ camera) at once, and 50 times a second anyway; the gamepad's buttons, the keyboard and
/// the G12's keys run the screen's commands.
class DriveInput {
  DriveInput(this.c);

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  Timer? _loop;
  StreamSubscription<GamepadButton>? _buttons;
  StreamSubscription<SkydroidKey>? _keys;
  StreamSubscription<int>? _levels;

  /// The H12's sticks were live at the last drive tick (the touch sticks hide meanwhile).
  bool _skydroidLive = false;

  /// Starts reading; [stop] ends it.
  void start() {
    _loop = Timer.periodic(const Duration(milliseconds: 20), (_) => _drive());
    // a new reading goes out from its own event, synchronously: no timer between stick and robot
    s.skydroid.addListener(_drive);
    s.gamepad.addListener(_drive);
    s.sticks.addListener(_drive);
    _buttons = s.gamepad.presses.listen(_onButton);
    _keys = s.skydroid.presses.listen(_onSkydroidKey);
    _levels = s.skydroid.levels.listen(c.setGear);
    s.sticks.rest(); // a touch stick held when the last drive screen closed
    HardwareKeyboard.instance.addHandler(_onKey);
    s.gamepad.refresh(); // the plugin may not have listed the controls yet at app start
  }

  /// Ends reading and zeroes the client's velocity, which its tick would otherwise keep sending.
  void stop() {
    _loop?.cancel();
    s.skydroid.removeListener(_drive);
    s.gamepad.removeListener(_drive);
    s.sticks.removeListener(_drive);
    _buttons?.cancel();
    _keys?.cancel();
    _levels?.cancel();
    s.sticks.rest();
    client.drive(0, 0, 0);
    HardwareKeyboard.instance.removeHandler(_onKey);
  }

  /// Changes what the screen shows.
  void _update(VoidCallback change) {
    change();
    c.refresh();
  }

  /// From the live sticks (H12, gamepad or touch), on each of their events and every 20 ms; the
  /// client only sends in REMOTE mode.
  void _drive() {
    final live = s.skydroid.live;
    if (live != _skydroidLive) _update(() => _skydroidLive = live);
    final sticks = s.sticks.read(s.settings);
    final pivot = c.pivot;
    // a page or a dialog over the screen, the charging program, JOY or the feature switched off
    // end a held pivot button
    if (pivot.held != 0 && !pivot.holdable) pivot.end(pivot.held);
    if (!c.ptzShown) {
      // left the PTZ picture: the sticks drive the robot, the camera stops
      if (c.ptz.joy) _update(() => c.ptz.joy = false);
      c.ptz.stop();
    } else if (c.ptz.joy) {
      // JOY: left stick pans and tilts, the right one zooms; the robot stands still
      client.drive(0, 0, 0);
      c.ptz.send(c.covers > 0 ? (0, 0, 0) : (sticks.right, sticks.forward, sticks.turn));
      return;
    } else {
      // the D-pad pans and tilts, L2 / R2 zoom, a finger on the picture too; the sticks drive
      c.ptz.send(c.covers > 0 ? (0, 0, 0) : c.ptz.fromPad() ?? c.ptz.touch);
    }
    if (pivot.held != 0) {
      // a held pivot button turns at the full rate, whatever the gear; the sticks wait
      client.drive(0, 0, pivot.rate);
      _takeOver(pushing: true);
      return;
    }
    pivot.sticks(moved: sticks.hold && sticks.strongest > 0);
    if (c.covers > 0 || !sticks.hold || pivot.sticksWait) {
      client.drive(0, 0, 0);
      c.hinted = false;
      return;
    }
    final limits = client.welcome?.limits ?? PivotControl.defaultLimits;
    final scale = AppSettings.speedScale[s.settings.gear - 1];
    final (forward, right, turn) = StickFeel.shape(sticks.forward, sticks.right, sticks.turn);
    // stick up = forward (+x), stick right = right (-y), turn right = clockwise (-z)
    client.drive(
      forward * limits[0] * scale,
      -right * limits[1] * scale,
      -turn * limits[2] * scale,
    );

    _takeOver(pushing: sticks.strongest > 0.4);
  }

  /// Sticks or a pivot button pushed: a standing robot in AUTO is taken over into REMOTE; a
  /// patrol or the robot's own charging program says why the robot does not follow.
  void _takeOver({required bool pushing}) {
    final state = client.state;
    if (pushing &&
        !c.hinted &&
        client.status == LinkStatus.connected &&
        state.seq != 0 && // the robot has said what it is doing (a patrol is not taken over blind)
        (!state.remote || state.dockLocked) &&
        !state.estop) {
      c.hinted = true;
      final patrolling = !DriveController.idleNav.contains(state.nav) && !state.navPaused;
      if (state.dockLocked) {
        // the robot's own charging program has it: the sticks do nothing, say why
        c.show(Toast(s.t('dock_locked_hint'), color: Palette.caution, icon: Icons.lock_rounded));
      } else if (patrolling) {
        // a patrol under way keeps the robot: pause it first
        c.show(Toast(s.t('patrol_hint'), color: Palette.auto, icon: Icons.info_outline_rounded));
      } else if (!c.busy.contains('set_mode')) {
        // standing or paused: the sticks take it over
        c.setMode('remote');
      }
    }
    if (!pushing) c.hinted = false;
  }

  void _onButton(GamepadButton button) {
    if (button == GamepadButton.b) {
      c.estop(StopSource.gamepad); // STOP works from every page
      return;
    }
    if (c.covers > 0) return; // settings, routes or a dialog is open
    final shift = s.gamepad.pressed(GamepadButton.leftBumper);
    switch (button) {
      case GamepadButton.start:
        c.setMode(client.state.remote ? 'auto' : 'remote');
      case GamepadButton.back:
        c.swapViews();
      case GamepadButton.dpadUp when !c.ptzShown:
        c.setGear(s.settings.gear + 1);
      case GamepadButton.dpadDown when !c.ptzShown:
        c.setGear(s.settings.gear - 1);
      case GamepadButton.a when shift:
        c.runRobotAction('stand_up');
      case GamepadButton.y when shift:
        c.runRobotAction('sit_down');
      case GamepadButton.y when c.ptzShown || c.ptz.joy:
        c.togglePtzJoy();
      default:
        break;
    }
  }

  /// A keyboard (a desktop, a phone with one): Space STOP, M AUTO / REMOTE, V swap the views,
  /// 1 2 3 the speed level. W A S D, Q E and the arrows drive ([Sticks]).
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      c.estop(StopSource.keyboard);
      return true;
    }
    if (c.covers > 0) return false;
    if (key == LogicalKeyboardKey.keyM) {
      c.setMode(client.state.remote ? 'auto' : 'remote');
    } else if (key == LogicalKeyboardKey.keyV) {
      c.swapViews();
    } else if (key == LogicalKeyboardKey.digit1) {
      c.setGear(1);
    } else if (key == LogicalKeyboardKey.digit2) {
      c.setGear(2);
    } else if (key == LogicalKeyboardKey.digit3) {
      c.setGear(3);
    } else {
      return false;
    }
    return true;
  }

  /// The H12's keys: B is STOP everywhere; A switches AUTO / REMOTE, C and D the speed level
  /// (the E switch sets it too).
  void _onSkydroidKey(SkydroidKey key) {
    if (key == SkydroidKey.b) {
      c.estop(StopSource.key);
      return;
    }
    if (c.covers > 0) return;
    switch (key) {
      case SkydroidKey.a:
        c.setMode(client.state.remote ? 'auto' : 'remote');
      case SkydroidKey.c:
        c.setGear(s.settings.gear - 1);
      case SkydroidKey.d:
        c.setGear(s.settings.gear + 1);
      case SkydroidKey.b:
        break;
    }
  }
}
