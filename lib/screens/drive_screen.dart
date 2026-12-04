import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gamepads/gamepads.dart';

import '../app/app_settings.dart';
import '../app/services.dart';
import '../input/skydroid_input.dart';
import '../l10n/l10n.dart' show categoryLabel;
import '../net/teleop_client.dart';
import '../protocol/messages.dart' show Battery, RobotState, formatDistance, formatDuration;
import '../robots/robot_actions.dart';
import '../robots/robots.dart';
import '../theme/theme.dart';
import '../widgets/camera/camera_view.dart';
import '../widgets/estop_button.dart';
import '../widgets/glass.dart';
import '../widgets/info_badge.dart';
import '../widgets/map/map_view.dart';
import '../widgets/map/map_viewport.dart';
import '../widgets/ptz_pad.dart';
import '../widgets/segments.dart';
import '../widgets/signal_bars.dart';
import '../widgets/status_cell.dart';
import '../widgets/tile.dart';
import '../widgets/toast.dart';
import '../widgets/touch_stick.dart';
import 'patrol/inspection_look.dart';
import 'patrol/patrol_screen.dart';
import 'routes/routes_screen.dart';
import 'settings/settings_screen.dart';

/// Home while connected: the camera and the map (tap the small box to swap them), STOP and the
/// robot's own actions on the right, mapping, patrol, the camera recorder and an inspection at
/// the bottom. Driving is on the Skydroid H12's sticks, a gamepad, or the touch sticks when
/// neither is there; touch is otherwise for the views (pinch and drag the big map).
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key, required this.services});

  final Services services;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  /// Navigation states in which no patrol is under way (Start shows instead of Pause).
  static const _idleNav = {'NAV_INACTIVE', 'NO_PATH', 'PAUSED', 'GOAL_REACHED'};

  Services get s => widget.services;
  TeleopClient get client => widget.services.client;

  final Set<String> _busy = {};
  Toast? _toast;
  Timer? _toastTimer;
  Timer? _loop;
  bool _hinted = false;
  bool _suspended = false;

  /// Pages and dialogs open over this screen; the sticks rest meanwhile.
  int _covers = 0;

  /// What the map shows, for both views and the buttons under the small one.
  final _viewport = MapViewport();

  /// The drawer with every action of the robot is open.
  bool _actionsOpen = false;

  /// How far the big camera picture is pinched in (1: whole).
  double _cameraZoom = 1;

  /// Battery readings of the last minutes, for the time left.
  final _batterySeen = <(DateTime, double)>[];

  /// The sticks move the PTZ camera (JOY), the robot stands still meanwhile.
  bool _ptzJoy = false;
  (double, double, double) _ptzSent = (0, 0, 0);

  /// The PTZ speeds a finger on its picture asks for, and where that drag started.
  (double, double, double) _ptzTouch = (0, 0, 0);
  Offset? _ptzTouchFrom;

  /// A PTZ camera's picture is the big view.
  bool get _ptzShown => s.settings.mainView != 'map' && (_camera?.ptz ?? false);

  void _togglePtzJoy() {
    if (!_ptzShown && !_ptzJoy) return;
    setState(() => _ptzJoy = !_ptzJoy);
    client.drive(0, 0, 0);
    _stopPtz();
    _show(
      Toast(
        s.t(_ptzJoy ? 'ptz_joy_on' : 'ptz_joy_off'),
        color: Palette.auto,
        icon: Icons.sports_esports_rounded,
      ),
    );
  }

  void _sendPtz((double, double, double) next) {
    if (next == _ptzSent) return;
    _ptzSent = next;
    client.ptz(next.$1, next.$2, next.$3);
  }

  /// The gamepad's D-pad (pan, tilt) and triggers (zoom), or null when none is held.
  (double, double, double)? _ptzFromPad() {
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

  void _stopPtz() {
    if (_ptzSent == (0.0, 0.0, 0.0)) return;
    _ptzSent = (0, 0, 0);
    client.ptz(0, 0, 0);
  }

  /// The route being recorded: since when, and the stop points marked in it.
  DateTime? _recordingSince;
  final List<Offset> _marks = [];

  /// Inspection findings already seen, so only a new one raises a toast.
  int? _seenReports;

  StreamSubscription<GamepadButton>? _buttons;
  StreamSubscription<SkydroidKey>? _keys;
  StreamSubscription<int>? _levels;

  /// The H12's sticks were live at the last drive tick (the touch sticks hide meanwhile).
  bool _skydroidLive = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _loop = Timer.periodic(const Duration(milliseconds: 30), (_) => _drive());
    _buttons = s.gamepad.presses.listen(_onButton);
    _keys = s.skydroid.presses.listen(_onSkydroidKey);
    _levels = s.skydroid.levels.listen(_setGear);
    _lifecycle = AppLifecycleListener(onInactive: _rest, onPause: _suspend, onResume: _resume);
    s.sticks.rest(); // a touch stick held when the last drive screen closed
    HardwareKeyboard.instance.addHandler(_onKey);
    client.addListener(_onClient);
    s.settings.addListener(_syncStreams);
    s.video.addListener(_syncStreams);
    s.gamepad.refresh(); // the plugin may not have listed the controls yet at app start
    // after the first frame: setting the streams notifies the screens below while this one builds
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onClient();
    });
  }

  @override
  void dispose() {
    _loop?.cancel();
    _toastTimer?.cancel();
    _buttons?.cancel();
    _keys?.cancel();
    _levels?.cancel();
    _lifecycle.dispose();
    s.sticks.rest();
    HardwareKeyboard.instance.removeHandler(_onKey);
    client.removeListener(_onClient);
    s.settings.removeListener(_syncStreams);
    s.video.removeListener(_syncStreams);
    s.video.want(null, '');
    _viewport.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- input

  /// 33 Hz from the live sticks (H12, gamepad or touch); the client only sends in REMOTE mode.
  void _drive() {
    final live = s.skydroid.live;
    if (live != _skydroidLive && mounted) setState(() => _skydroidLive = live);
    final sticks = s.sticks.read(s.settings);
    if (!_ptzShown) {
      // left the PTZ picture: the sticks drive the robot, the camera stops
      if (_ptzJoy) setState(() => _ptzJoy = false);
      _stopPtz();
    } else if (_ptzJoy) {
      // JOY: left stick pans and tilts, the right one zooms; the robot stands still
      client.drive(0, 0, 0);
      _sendPtz(_covers > 0 ? (0, 0, 0) : (sticks.right, sticks.forward, sticks.turn));
      return;
    } else {
      // the D-pad pans and tilts, L2 / R2 zoom, a finger on the picture too; the sticks drive
      _sendPtz(_covers > 0 ? (0, 0, 0) : _ptzFromPad() ?? _ptzTouch);
    }
    if (_covers > 0 || !sticks.hold) {
      client.drive(0, 0, 0);
      _hinted = false;
      return;
    }
    final limits = client.welcome?.limits ?? const [0.5, 0.3, 1.0];
    final scale = AppSettings.speedScale[s.settings.gear - 1];
    // stick up = forward (+x), stick right = right (-y), turn right = clockwise (-z)
    client.drive(
      sticks.forward * limits[0] * scale,
      -sticks.right * limits[1] * scale,
      -sticks.turn * limits[2] * scale,
    );

    final pushing = sticks.strongest > 0.4;
    final state = client.state;
    if (pushing &&
        !_hinted &&
        client.status == LinkStatus.connected &&
        state.seq != 0 && // the robot has said what it is doing (a patrol is not taken over blind)
        !state.remote &&
        !state.estop) {
      _hinted = true;
      final patrolling = !_idleNav.contains(state.nav) && !state.navPaused;
      if (patrolling) {
        // a patrol under way keeps the robot: pause it first
        _show(Toast(s.t('patrol_hint'), color: Palette.auto, icon: Icons.info_outline_rounded));
      } else if (!_busy.contains('set_mode')) {
        // standing or paused: the sticks take it over
        _setMode('remote');
      }
    }
    if (!pushing) _hinted = false;
  }

  void _onButton(GamepadButton button) {
    if (button == GamepadButton.b) {
      _estop(); // STOP works from every page
      return;
    }
    if (_covers > 0) return; // settings, routes or a dialog is open
    final shift = s.gamepad.pressed(GamepadButton.leftBumper);
    switch (button) {
      case GamepadButton.start:
        _setMode(client.state.remote ? 'auto' : 'remote');
      case GamepadButton.back:
        _swapViews();
      case GamepadButton.dpadUp when !_ptzShown:
        _setGear(s.settings.gear + 1);
      case GamepadButton.dpadDown when !_ptzShown:
        _setGear(s.settings.gear - 1);
      case GamepadButton.a when shift:
        _robotAction('stand_up');
      case GamepadButton.y when shift:
        _robotAction('sit_down');
      case GamepadButton.y when _ptzShown || _ptzJoy:
        _togglePtzJoy();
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
      _estop();
      return true;
    }
    if (_covers > 0) return false;
    if (key == LogicalKeyboardKey.keyM) {
      _setMode(client.state.remote ? 'auto' : 'remote');
    } else if (key == LogicalKeyboardKey.keyV) {
      _swapViews();
    } else if (key == LogicalKeyboardKey.digit1) {
      _setGear(1);
    } else if (key == LogicalKeyboardKey.digit2) {
      _setGear(2);
    } else if (key == LogicalKeyboardKey.digit3) {
      _setGear(3);
    } else {
      return false;
    }
    return true;
  }

  /// The H12's keys: B is STOP everywhere; A switches AUTO / REMOTE, C and D the speed level
  /// (the E switch sets it too).
  void _onSkydroidKey(SkydroidKey key) {
    if (key == SkydroidKey.b) {
      _estop();
      return;
    }
    if (_covers > 0) return;
    switch (key) {
      case SkydroidKey.a:
        _setMode(client.state.remote ? 'auto' : 'remote');
      case SkydroidKey.c:
        _setGear(s.settings.gear - 1);
      case SkydroidKey.d:
        _setGear(s.settings.gear + 1);
      case SkydroidKey.b:
        break;
    }
  }

  /// Follows the robot's recording flag and inspection findings; a reconnect (no telemetry yet)
  /// changes nothing.
  void _onClient() {
    _syncStreams();
    final state = client.state;
    if (client.status != LinkStatus.connected || state.seq == 0) {
      _seenReports = null;
      return;
    }
    if (state.recording) {
      _recordingSince ??= DateTime.now();
    } else {
      _recordingSince = null;
    }
    _noticeFinding();
  }

  /// A new finding of the robot's inspection: a toast with what it saw.
  void _noticeFinding() {
    final inspection = client.state.inspection;
    if (inspection == null) return;
    final seen = _seenReports;
    _seenReports = inspection.reports;
    final last = inspection.last;
    if (seen == null || inspection.reports <= seen || last == null || last.clear) return;
    HapticFeedback.mediumImpact();
    final what = categoryLabel(s.settings.language, last.category);
    _show(
      Toast(s.t('finding', {'what': what}), color: Palette.caution, icon: Icons.report_rounded),
    );
  }

  /// Streams for the settings (here or on the settings page) and the link. The camera comes over
  /// WebRTC when the robot offers it, as JPEG frames until that plays and whenever it fails.
  void _syncStreams() {
    final settings = s.settings;
    // the first camera before any choice, so the robot streams the default one
    final cameras = _cameras;
    if (client.cameraName.isEmpty && cameras.isNotEmpty && client.isLive) {
      client.cameraName = cameras.first.id;
    }
    // WebRTC carries the robot's default camera; the others come as JPEG frames
    final onDefault = cameras.isEmpty || client.cameraName == cameras.first.id;
    final offer = client.welcome?.video;
    final whep = settings.video && client.isLive && offer != null && onDefault
        ? offer.whep(client.host)
        : null;
    s.video.want(whep, client.token);
    final jpeg = settings.video && s.video.renderer == null; // what the camera view can show
    final webrtc = whep != null;
    if (client.cameraEnabled != jpeg ||
        client.videoEnabled != webrtc ||
        client.lidarEnabled != settings.lidar ||
        client.cameraFps != settings.cameraFps) {
      client.setStreams(
        camera: jpeg,
        video: webrtc,
        lidar: settings.lidar,
        fps: settings.cameraFps,
      );
    }
  }

  // ---------------------------------------------------------------- actions

  Future<CommandResult> _run(
    String name, {
    Map<String, Object?> args = const {},
    String? label,
    bool quiet = false,
  }) async {
    setState(() => _busy.add(name));
    final result = await client.command(name, args);
    if (!mounted) return result;
    setState(() => _busy.remove(name));
    if (!result.ok || !quiet) {
      final text = label ?? name;
      _show(
        result.ok
            ? Toast(text, color: Palette.ok, icon: Icons.check_circle_rounded)
            : Toast(
                '$text: ${result.message.isEmpty ? s.t('failed') : result.message}',
                color: Palette.stop,
                icon: Icons.error_rounded,
              ),
      );
    }
    return result;
  }

  /// Holding the trip panel: the robot starts its trip meter again from zero.
  void _resetTrip() {
    HapticFeedback.mediumImpact();
    _run('trip_reset', label: s.t('trip_reset'));
  }

  void _estop() {
    HapticFeedback.heavyImpact();
    _show(Toast(s.t('estop_sent'), color: Palette.stop, icon: Icons.pan_tool_rounded));
    client.estop().then((result) {
      if (mounted && !result.ok) {
        _show(Toast('E-stop: ${result.message}', color: Palette.stop, icon: Icons.error_rounded));
      }
    });
  }

  void _setMode(String mode) {
    if (_busy.contains('set_mode')) return;
    // AUTO asked for with a stick pushed: the sticks do not take the robot straight back
    if (mode == 'auto') _hinted = true;
    _run('set_mode', args: {'mode': mode}, label: mode.toUpperCase(), quiet: true);
  }

  void _setGear(int gear) {
    final next = math.min(3, math.max(1, gear));
    if (next == s.settings.gear) return;
    HapticFeedback.selectionClick();
    s.settings.update(gear: next);
    _show(
      Toast(s.t('speed_toast', {'n': next, 'name': s.t('speed_$next')}), icon: Icons.speed_rounded),
    );
  }

  void _swapViews() {
    HapticFeedback.selectionClick();
    s.settings.update(mainView: s.settings.mainView == 'map' ? 'camera' : 'map');
  }

  Future<void> _toggleRecording() async {
    if (client.state.recording) {
      await _run('record_stop', label: s.t('record_saved'));
      return;
    }
    final result = await _run('record_start', label: s.t('record_started'));
    if (!result.ok || !mounted) return;
    // a fresh route: the map shows only what this recording covers
    setState(() {
      _recordingSince = DateTime.now();
      _marks.clear();
      client.clearTrail();
    });
  }

  // ---------------------------------------------------------------- the robot's profile

  /// This robot's model (assets/robots.json): the one it names, else the one connected to.
  RobotProfile get _profile => robotByKind(client.welcome?.robot ?? '') ?? s.settings.robot;

  /// Its cameras: the robot's own list when it sends one (labelled from the profile), else the
  /// profile's.
  List<RobotCamera> get _cameras {
    final known = _profile.cameras;
    final offered = client.welcome?.cameras ?? const <String>[];
    if (offered.isEmpty) return known;
    return [
      for (final id in offered)
        known.where((c) => c.id == id).firstOrNull ?? RobotCamera(id, id, id),
    ];
  }

  /// The camera shown: the one asked for, else the first.
  RobotCamera? get _camera {
    final cameras = _cameras;
    if (cameras.isEmpty) return null;
    return cameras.where((c) => c.id == client.cameraName).firstOrNull ?? cameras.first;
  }

  void _pickCamera(String id) {
    if (id == client.cameraName) return;
    client.setStreams(cameraName: id);
    _syncStreams();
  }

  /// The robot's own commands it offers (all of the profile's when it does not say).
  bool _offers(String name) {
    final offered = client.welcome?.robotCommands ?? const <String>[];
    return offered.isEmpty || offered.contains(name);
  }

  /// The four on the rail.
  List<RobotAction> get _basicActions => [
    for (final ref in _profile.basic)
      if (_offers(ref.name)) _actionOf(ref),
  ];

  /// The rest, in their groups; what the robot offers beyond its profile goes to "other".
  List<(String, List<RobotAction>)> get _moreActions {
    final profile = _profile;
    final listed = {
      for (final ref in profile.basic) ref.name,
      for (final group in profile.more)
        for (final ref in group.items) ref.name,
    };
    final groups = <(String, List<RobotAction>)>[
      for (final group in profile.more)
        (
          group.id,
          [
            for (final ref in group.items)
              if (_offers(ref.name)) _actionOf(ref),
          ],
        ),
    ];
    final others = [
      for (final name in client.welcome?.robotCommands ?? const <String>[])
        if (!listed.contains(name)) robotAction(name),
    ];
    return [
      for (final group in groups)
        if (group.$2.isNotEmpty) group,
      if (others.isNotEmpty) ('other', others),
    ];
  }

  RobotAction _actionOf(ActionRef ref) {
    final known = robotAction(ref.name);
    if (ref.labelId == null && ref.labelEn == null && ref.confirm == null) return known;
    return RobotAction(
      ref.name,
      known.icon,
      ref.labelId ?? ref.labelEn ?? known.labelId,
      ref.labelEn ?? ref.labelId ?? known.labelEn,
      confirm: ref.confirm ?? known.confirm,
    );
  }

  /// Takes the PTZ camera's pose into the route being recorded, at the robot's place now.
  Future<void> _addPtzPose() async {
    final result = await _run('ptz_add_pose', label: s.t('ptz_pose_added'), quiet: true);
    if (result.ok && mounted) {
      final n = client.state.ptz?.poses;
      _show(
        Toast(
          n == null ? s.t('ptz_pose_added') : '${s.t('ptz_pose_added')} ($n)',
          color: Palette.auto,
          icon: Icons.add_a_photo_rounded,
        ),
      );
    }
  }

  Future<void> _markStop() async {
    final pose = client.state.pose;
    final dwell = s.settings.stopDwell;
    final result = await _run(
      'mark_stop',
      args: {'dwell': dwell},
      label: s.t('stop_marked', {'s': dwell.round()}),
    );
    if (result.ok && pose != null && mounted) setState(() => _marks.add(Offset(pose.x, pose.y)));
  }

  /// Start, pause or resume the patrol; starting or resuming hands the robot to AUTO first.
  Future<void> _navPrimary() async {
    final state = client.state;
    final starting = state.navPaused || _idleNav.contains(state.nav);
    if (starting && state.remote) {
      // the patrol drives: hand the robot to the navigation first
      final handed = await _run('set_mode', args: {'mode': 'auto'}, label: 'AUTO', quiet: true);
      if (!handed.ok || !mounted) return;
    }
    if (state.navPaused) {
      await _run('nav_resume', label: s.t('nav_resumed'));
    } else if (!_idleNav.contains(state.nav)) {
      await _run('nav_pause', label: s.t('nav_paused'));
    } else {
      await _run('nav_start', label: s.t('nav_started'));
    }
  }

  void _robotAction(String name) {
    final commands = client.welcome?.robotCommands ?? const <String>[];
    if (commands.contains(name)) _runAction(robotAction(name));
  }

  Future<void> _runAction(RobotAction action) async {
    final label = action.label(s.settings.language);
    if (action.confirm) {
      final ok = await _confirm(
        s.t('confirm_action', {'action': label}),
        s.t('confirm_action_body'),
        s.t('run'),
      );
      if (!ok || !mounted) return;
    }
    await _run(action.name, label: label);
  }

  void _show(Toast toast) {
    _toastTimer?.cancel();
    setState(() => _toast = toast);
    // a failure or a warning stays long enough to read
    final long = toast.color == Palette.stop || toast.color == Palette.caution;
    _toastTimer = Timer(Duration(milliseconds: long ? 6000 : 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  /// Runs [open] (a page or a dialog over this screen) with the sticks at rest until it closes.
  Future<T> _cover<T>(Future<T> Function() open) async {
    _covers++;
    client.drive(0, 0, 0);
    try {
      return await open();
    } finally {
      _covers--;
    }
  }

  Future<void> _push(Widget page) =>
      _cover(() => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page)));

  Future<void> _openSettings() => _push(SettingsScreen(services: s, onLeave: _leave));

  Future<void> _openRoutes() => _push(RoutesScreen(services: s, onRun: _run));

  Future<void> _openPatrol() =>
      _push(PatrolScreen(client: client, language: s.settings.language, onRun: _run));

  Future<bool> _confirm(String title, String body, String action) async {
    final result = await _cover(
      () => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Palette.panel,
          title: Text(title, style: Txt.title),
          content: Text(body, style: Txt.body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(s.t('cancel')),
            ),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
          ],
        ),
      ),
    );
    return result ?? false;
  }

  Future<void> _leave() async {
    final ok = await _confirm(s.t('leave'), s.t('leave_body'), s.t('disconnect'));
    if (!ok || !mounted) return;
    _exit();
  }

  void _exit() {
    client.disconnect();
    Navigator.of(context).pop();
  }

  /// The app lost the focus (the notification shade, a system dialog) or left the screen: the
  /// sticks' and buttons' events stop coming, so what they last read must not drive on.
  void _rest() {
    s.gamepad.rest();
    s.sticks.rest();
    client.drive(0, 0, 0);
  }

  /// The app went to the background: let the robot go rather than hold a session.
  void _suspend() {
    _rest();
    if (client.status == LinkStatus.idle) return;
    _suspended = true;
    client.disconnect();
  }

  void _resume() {
    if (!_suspended) return;
    _suspended = false;
    client.retry();
  }

  // ---------------------------------------------------------------- layout

  /// Room the floating status bar, the bottom bar and the rail take at the edges.
  static const _topHeight = 52.0;
  static const _bottomHeight = 62.0;
  static const _railWidth = 80.0;

  /// The panels' see-through dark, as solid as the settings say.
  Color get _glass => const Color(0xFF0B1216).withValues(alpha: s.settings.panelOpacity);

  BoxDecoration _glassBox([double radius = 18]) => BoxDecoration(
    color: _glass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: const Color(0x1AFFFFFF)),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Palette.night,
        body: ListenableBuilder(
          listenable: Listenable.merge([client, s.settings, s.video]),
          builder: (context, _) =>
              LayoutBuilder(builder: (context, constraints) => _layout(constraints.biggest)),
        ),
      ),
    );
  }

  /// The big view fills the screen; over it float the status bar (middle top), the bottom bar
  /// (mode left, the tools that apply now in the middle, speed right), the rail (STOP and the
  /// robot's actions), the small view, the figures and the notices, all see-through.
  Widget _layout(Size size) {
    final state = client.state;
    final mapMain = s.settings.mainView == 'map';
    final side = (size.width * 0.27).clamp(168.0, 250.0);
    final insetHeight = side * 0.6;
    const viewTop = _topHeight;
    final overlay = _linkOverlay();
    final camera = _camera;

    // The touch sticks mirror each other, as far from the left edge as from the right one (where
    // the rail is). With room under the small view they sit in the two lower corners, beside the
    // bottom bar and clear of the picture's middle; on a short or narrow screen above the bar.
    const stick = 128.0;
    const stickEdge = _railWidth + 6;
    final sticksLow =
        _touchSticks &&
        size.height - 28 - stick >= viewTop + insetHeight + 6 + 36 && // the view buttons end there
        size.width - 2 * (stickEdge + stick + 8) >= 300;
    final stickBottom = sticksLow ? 28.0 : _bottomHeight + 34;
    final stickLeft = sticksLow ? stickEdge : side + 18;
    final besideSticks = sticksLow ? stickEdge + stick + 8 : 8.0;

    final cameraView = CameraView(
      frames: client.cameraFrame,
      enabled: s.settings.video,
      offText: s.t('camera_off'),
      waitText: s.t('camera_wait'),
      tags: state.tags,
      people: state.people?.on == true && state.people?.state == 'running'
          ? state.people!.boxes
          : const [],
      webrtc: s.video.renderer,
      fit: camera?.panorama == true ? BoxFit.contain : BoxFit.cover,
      split: camera?.dual == true ? (s.t('ptz_visible'), s.t('ptz_thermal')) : null,
      // pinch zoom on the big picture of any camera but the PTZ (that one zooms itself)
      zoomable: !mapMain && camera?.ptz != true,
      zoomKey: camera?.id ?? '',
      onZoom: (scale) {
        if ((scale - _cameraZoom).abs() > 0.05) setState(() => _cameraZoom = scale);
      },
      label: mapMain ? camera?.label(s.settings.language) : null,
      badges: mapMain ? _cameraBadges(compact: true) : const [],
    );
    final map = MapView(
      viewport: _viewport,
      points: client.lidarPoints,
      route: client.routePoints,
      trail: client.trail,
      marks: state.recording ? _marks : const [],
      pose: state.pose,
      modeColor: Palette.forMode(state.mode),
      lidar: client.lidarEnabled,
      notLocalizedText: s.t('not_localized'),
      compact: !mapMain,
      colorMode: s.settings.lidarColor,
      afterglow: s.settings.lidarTrail,
      insets: EdgeInsets.only(
        left: side + 16,
        top: viewTop + 40,
        bottom: _bottomHeight + 36,
        right: _railWidth + 8,
      ),
    );

    return Stack(
      children: [
        // the big view, the whole screen; both views keep their key when they swap, so the video
        // keeps playing
        Positioned.fill(
          key: ValueKey(mapMain ? 'map' : 'camera'),
          child: _ViewBox(child: mapMain ? map : cameraView),
        ),

        // the small view, its buttons and the telemetry, down the left of the view
        Positioned(
          key: ValueKey(mapMain ? 'camera' : 'map'),
          left: 8,
          top: viewTop,
          width: side,
          height: insetHeight,
          child: _ViewBox(onTap: _swapViews, child: mapMain ? cameraView : map),
        ),
        Positioned(
          key: const ValueKey('view-buttons'),
          left: 8,
          top: viewTop + insetHeight + 6,
          width: side,
          // the map listens to the viewport itself: a pinch does not rebuild the whole screen
          child: ListenableBuilder(listenable: _viewport, builder: (context, _) => _viewButtons()),
        ),
        // trip, lidar and the robot's computer in one line along the bottom of the view
        // what the robot reports, low on the left; how far the view is zoomed, low on the right
        // (where the map draws its scale)
        Positioned(
          key: const ValueKey('info'),
          // with touch sticks it keeps clear of them: between the two in the corners, or ending
          // at the small view (a second line would run under the stick beside it)
          left: sticksLow ? besideSticks + 8 : 16,
          right: sticksLow
              ? size.width / 2
              : (_touchSticks ? size.width - side - 8 : size.width / 2),
          bottom: _bottomHeight + 2,
          child: Align(alignment: Alignment.centerLeft, child: _infoStrip(mapMain)),
        ),
        Positioned(
          key: const ValueKey('zoom'),
          right: sticksLow ? besideSticks + 8 : _railWidth + 10,
          bottom: _bottomHeight + 2,
          child: _zoomFigures(mapMain),
        ),

        if (_ptzShown) ...[
          // drag the picture to pan and tilt, pinch to zoom
          Positioned.fill(
            key: const ValueKey('ptz-touch'),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onScaleStart: (d) => _ptzTouchFrom = d.localFocalPoint,
              onScaleUpdate: (d) {
                final from = _ptzTouchFrom ?? d.localFocalPoint;
                final move = d.localFocalPoint - from;
                double speed(double v) => (v / 90).clamp(-1.0, 1.0);
                final zoom = d.pointerCount > 1 && (d.scale - 1).abs() > 0.05
                    ? ((d.scale - 1) * 3).clamp(-1.0, 1.0)
                    : 0.0;
                _ptzTouch = zoom != 0 ? (0, 0, zoom) : (speed(move.dx), speed(-move.dy), 0);
              },
              onScaleEnd: (_) {
                _ptzTouchFrom = null;
                _ptzTouch = (0, 0, 0);
              },
            ),
          ),
          if (s.settings.controller != Controller.retroid)
            Positioned(
              key: const ValueKey('ptz-joy'),
              right: _railWidth + 4,
              bottom: _touchSticks ? stickBottom + stick + 8 : _bottomHeight + 36,
              child: PtzJoyChip(on: _ptzJoy, onTap: _togglePtzJoy),
            ),
        ],

        if (_touchSticks) ...[
          Positioned(
            key: const ValueKey('stick-left'),
            left: stickLeft,
            bottom: stickBottom,
            child: TouchStick(
              size: stick,
              onChanged: (value) => s.sticks.touch(left: value),
            ),
          ),
          Positioned(
            key: const ValueKey('stick-right'),
            right: stickEdge,
            bottom: stickBottom,
            child: TouchStick(
              size: stick,
              horizontalOnly: true,
              onChanged: (value) => s.sticks.touch(right: value),
            ),
          ),
        ],

        // the camera choice and the notices, over the middle of the view; after the sticks, whose
        // touch square would otherwise take the touches of "hold to release" on a short screen
        Positioned(
          key: const ValueKey('notices'),
          left: side + 18,
          right: _railWidth + 4,
          top: viewTop,
          child: _notices(mapMain),
        ),

        // the robot's actions behind "More", sliding out of the rail
        AnimatedPositioned(
          key: const ValueKey('actions'),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: viewTop,
          bottom: _bottomHeight,
          right: _actionsOpen ? _railWidth : -320,
          width: 300,
          child: IgnorePointer(
            ignoring: !_actionsOpen,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: _actionsOpen ? 1 : 0,
              child: _actionDrawer(),
            ),
          ),
        ),

        Positioned(
          key: const ValueKey('top'),
          left: 8,
          right: 8,
          top: 6,
          height: 40,
          child: _statusBar(),
        ),
        Positioned(
          key: const ValueKey('rail'),
          top: viewTop,
          bottom: _bottomHeight,
          right: 8,
          width: 64,
          child: _rail(),
        ),
        Positioned(
          key: const ValueKey('bottom'),
          left: besideSticks,
          right: besideSticks,
          bottom: 6,
          height: 52,
          child: _bottomBar(),
        ),

        if (overlay != null) Positioned.fill(key: const ValueKey('overlay'), child: overlay),
      ],
    );
  }

  /// The touch sticks drive: the phone is the controller (or a pad that is not there yet).
  bool get _touchSticks => s.sticks.showTouch(s.settings);

  // ---------------------------------------------------------------- the status bar

  /// Disconnect on the left, settings on the right, and between them, in the middle, link,
  /// signal and ping, localization, protective field, health, the robot's internet and its
  /// battery (what is left of it, its temperature).
  Widget _statusBar() {
    final state = client.state;
    final rtt = client.rttMs;
    final signal = client.signal;
    final lossPct = (client.loss * 100).round();
    final net = state.net;
    final field = state.field;
    final battery = state.battery;
    final pct = battery?.percent;
    final batteryColor = pct == null
        ? Palette.muted
        : (pct < 20 ? Palette.stop : (pct < 35 ? Palette.caution : Palette.text));
    final left = _batteryLeft(battery);

    final cells = <Widget>[
      StatusCell(
        label: s.t('bar_signal'),
        value: CellValue(
          lead: SignalBars(level: signal, color: signal >= 2 ? Palette.ok : Palette.caution),
          text: [
            rtt == null ? '-- ms' : '${rtt.round()} ms',
            if (lossPct >= 2) '$lossPct%',
          ].join('  '),
        ),
      ),
      _localizationCell(state),
      if (field != null) _fieldCell(field),
      if (state.healthOk == false)
        StatusCell(
          label: s.t('bar_health'),
          onTap: () => _show(
            Toast(
              state.healthIssues.isEmpty ? s.t('health_issues') : state.healthIssues.join(', '),
              color: Palette.caution,
              icon: Icons.health_and_safety_rounded,
            ),
          ),
          value: CellValue(
            lead: const StatusLight(color: Palette.caution, size: 7),
            text: s.t('health_issues'),
          ),
        ),
      if (net != null)
        StatusCell(
          label: s.t('bar_net'),
          value: CellValue(
            lead: StatusLight(
              color: !net.online ? Palette.stop : (net.poor ? Palette.caution : Palette.ok),
              size: 7,
            ),
            text: net.online ? '${(net.ms ?? 0).round()} ms' : 'OFFLINE',
          ),
        ),
      StatusCell(
        label: s.t('bar_battery'),
        value: CellValue(
          lead: StatusLight(
            color: batteryColor == Palette.text ? Palette.ok : batteryColor,
            size: 7,
          ),
          text: [
            pct == null ? '--%' : '${pct.round()}%',
            left ?? '--',
            if (battery?.temperature != null) '${battery!.temperature!.round()}°C',
          ].join(' · '),
        ),
      ),
    ];

    return Center(
      child: Container(
        height: 40,
        decoration: _glassBox(20),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, cell) in cells.indexed) ...[
                if (i > 0) Container(width: 1, height: 20, color: Palette.line),
                cell,
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// What is left of the battery as time: the robot's own figure, else from how fast the
  /// percentage falls.
  String? _batteryLeft(Battery? battery) {
    final pct = battery?.percent;
    if (battery == null || pct == null) return null;
    var minutes = battery.minutes;
    final now = DateTime.now();
    _batterySeen.add((now, pct));
    _batterySeen.removeWhere((e) => now.difference(e.$1) > const Duration(minutes: 10));
    if (minutes == null && _batterySeen.length > 1) {
      final (t0, p0) = _batterySeen.first;
      final span = now.difference(t0).inSeconds / 60;
      final drop = p0 - pct;
      if (span >= 0.5 && drop > 0.02) minutes = pct / (drop / span);
    }
    if (minutes == null || !minutes.isFinite || minutes <= 0) return null;
    final m = minutes.round();
    return m >= 60
        ? s.t('left_h', {'h': m ~/ 60, 'm': (m % 60).toString().padLeft(2, '0')})
        : s.t('left_m', {'m': m});
  }

  /// Localization source: start pose (identity), AprilTag, RViz pose or none; tap for details.
  Widget _localizationCell(RobotState state) {
    final kind = state.localizationKind;
    final (color, icon) = switch (kind) {
      'tag' => (Palette.ok, Icons.qr_code_2_rounded),
      'pose' => (Palette.ok, Icons.ads_click_rounded),
      'start' => (Palette.caution, Icons.home_rounded),
      'other' => (Palette.ok, Icons.my_location_rounded),
      _ => (Palette.stop, Icons.location_disabled_rounded),
    };
    final label = s.t('loc_$kind');
    return StatusCell(
      label: s.t('bar_loc'),
      onTap: () => _show(
        Toast(kind == 'none' ? s.t('not_localized') : state.localization, color: color, icon: icon),
      ),
      value: CellValue(
        lead: StatusLight(color: color, size: 7),
        text: label,
      ),
    );
  }

  /// Protective field: clear, slowed, blocked, no scan, off.
  Widget _fieldCell(String field) {
    final (color, key) = switch (field) {
      'clear' => (Palette.ok, 'field_clear'),
      'limited' => (Palette.caution, 'field_limited'),
      'stop' => (Palette.stop, 'field_stop'),
      'stale' => (Palette.caution, 'field_stale'),
      _ => (Palette.muted, 'field_off'),
    };
    return StatusCell(
      label: s.t('bar_field'),
      onTap: () => _show(Toast(s.t(key), color: color, icon: Icons.shield_rounded)),
      value: CellValue(
        lead: StatusLight(color: color, size: 7),
        text: s.t(key),
      ),
    );
  }

  // ---------------------------------------------------------------- the left column

  /// Under the small view: swap the two views; the map follows the robot or shows the route,
  /// and the compass turns it north up or with the robot's heading.
  Widget _viewButtons() {
    final follow = _viewport.mode == MapMode.follow;
    final fit = _viewport.mode == MapMode.fit;
    final headingUp = _viewport.headingUp;
    final pose = client.state.pose;
    // not localized: the map shows the robot looking up, unturned
    final rotation = pose == null ? 0.0 : _viewport.rotationFor(pose.yaw);
    final turned = headingUp || _viewport.rotation.abs() > 0.01;
    Widget button(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool on = false,
      double angle = 0,
    }) => Expanded(
      child: Tooltip(
        message: label,
        child: Material(
          color: on ? Palette.auto.withValues(alpha: 0.28) : _glass,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: on ? Palette.auto : const Color(0x1AFFFFFF)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(
              height: 34,
              child: Transform.rotate(
                angle: angle,
                child: Icon(icon, size: 18, color: on ? Palette.auto : Palette.text),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        button(Icons.swap_horiz_rounded, s.t('swap_views'), _swapViews),
        const SizedBox(width: 5),
        button(Icons.gps_fixed_rounded, s.t('map_follow'), _viewport.follow, on: follow),
        const SizedBox(width: 5),
        button(Icons.zoom_out_map_rounded, s.t('map_fit'), _viewport.fit, on: fit),
        const SizedBox(width: 5),
        // the needle points to map north; turned or heading up: back to north up
        button(
          Icons.navigation_rounded,
          s.t(turned ? 'map_north' : 'map_heading'),
          turned ? _viewport.northUp : _viewport.trackHeading,
          on: headingUp,
          angle: -rotation,
        ),
      ],
    );
  }

  /// What the robot sees in the camera picture: the people in it and the AI's last finding
  /// (a tap opens the inspection page).
  List<Widget> _cameraBadges({required bool compact}) {
    final state = client.state;
    final language = s.settings.language;
    final people = state.people;
    final inspection = state.inspection;
    final badges = <Widget>[];
    if (people != null && people.on && people.state == 'running' && people.count != null) {
      final n = people.count!;
      badges.add(
        InfoBadge(
          icon: n > 0 ? Icons.person_rounded : Icons.person_outline_rounded,
          text: compact ? '$n' : (n == 1 ? s.t('person_one') : s.t('people_count', {'n': n})),
          color: n > 0 ? Palette.caution : Palette.muted,
        ),
      );
    }
    final last = inspection?.last;
    if (inspection != null && inspection.on && inspection.state == 'running' && last != null) {
      final what = last.clear ? s.t('cat_none') : categoryLabel(language, last.category);
      final age = last.age;
      badges.add(
        InfoBadge(
          icon: last.clear ? Icons.check_circle_rounded : Icons.report_rounded,
          text: compact || age == null ? what : '$what · ${s.t('ago_s', {'n': age})}',
          color: last.clear ? Palette.ok : (last.reported ? Palette.stop : Palette.caution),
          onTap: compact || !(client.welcome?.has('inspection_set') ?? false) ? null : _openPatrol,
        ),
      );
    }
    return badges;
  }

  /// One quiet line of figures along the bottom of the view: over the map the trip (hold to
  /// reset) and the lidar, over the camera what it sees (the AI's last finding, people); the
  /// robot's computer at the end of both.
  Widget _infoStrip(bool mapMain) {
    final state = client.state;
    final trip = state.trip;
    final load = state.load;
    final people = state.people;
    final inspection = state.inspection;
    final last = inspection?.last;
    final language = s.settings.language;
    String pct(double? v) => v == null ? '–' : '${v.round()}%';
    final items = <Widget>[
      if (mapMain && s.settings.showTrip && trip != null)
        GestureDetector(
          key: const ValueKey('trip'),
          behavior: HitTestBehavior.opaque,
          onLongPress: (client.welcome?.has('trip_reset') ?? false) ? _resetTrip : null,
          child: _figure(
            Icons.route_rounded,
            '${formatDistance(trip.distance)} · ${formatDuration(trip.movingSeconds)} · '
            '${trip.speed.toStringAsFixed(2)} m/s',
          ),
        ),
      if (mapMain && client.lidarEnabled && client.lidarCount > 0)
        _figure(
          Icons.radar_rounded,
          s.t('lidar_stats', {
            'n': client.lidarCount >= 1000
                ? '${(client.lidarCount / 1000).toStringAsFixed(1)}k'
                : '${client.lidarCount}',
            'hz': client.lidarHz.toStringAsFixed(client.lidarHz < 10 ? 1 : 0),
          }),
        ),
      if (!mapMain && inspection != null && inspection.on)
        GestureDetector(
          key: const ValueKey('ai'),
          behavior: HitTestBehavior.opaque,
          onTap: (client.welcome?.has('inspection_set') ?? false) ? _openPatrol : null,
          child: last == null || inspection.state != 'running'
              ? _figure(Icons.visibility_rounded, s.t('act_inspection'))
              : _figure(
                  last.clear ? Icons.check_circle_rounded : Icons.report_rounded,
                  [
                    'AI',
                    last.clear ? s.t('cat_none') : categoryLabel(language, last.category),
                    if (last.age != null) s.t('ago_s', {'n': last.age!}),
                  ].join(' · '),
                  color: last.clear ? Palette.ok : (last.reported ? Palette.stop : Palette.caution),
                ),
        ),
      if (!mapMain && people != null && people.on && people.state == 'running')
        _figure(
          Icons.person_rounded,
          people.count == null
              ? s.t('people_waiting')
              : (people.count == 1 ? s.t('person_one') : s.t('people_count', {'n': people.count!})),
          color: (people.count ?? 0) > 0 ? Palette.caution : Palette.text,
        ),
      if (s.settings.showLoad && load != null)
        _figure(
          Icons.memory_rounded,
          [
            'CPU ${pct(load.cpu)}',
            if (load.gpu != null) 'GPU ${pct(load.gpu)}',
            if (load.temp != null) '${load.temp!.round()}°C',
          ].join(' · '),
          color: (load.temp ?? 0) >= 80 || (load.cpu ?? 0) >= 90 ? Palette.caution : Palette.text,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 16, runSpacing: 2, children: items);
  }

  /// The PTZ's pan, tilt and zoom, or how far the camera picture is pinched in.
  Widget _zoomFigures(bool mapMain) {
    if (mapMain) return const SizedBox.shrink();
    if (_ptzShown) return PtzReadout(status: client.state.ptz, joystick: _ptzJoy);
    if (_cameraZoom < 1.05) return const SizedBox.shrink();
    return Text('${_cameraZoom.toStringAsFixed(1)}×', style: _figureStyle(Palette.text, 15));
  }

  /// Text straight on the picture: bright, with a shadow so it reads on any picture.
  static TextStyle _figureStyle(Color color, [double size = 12.5]) => Txt.figure.copyWith(
    fontSize: size,
    color: color,
    fontWeight: FontWeight.w700,
    shadows: const [Shadow(color: Color(0xE6000000), blurRadius: 6)],
  );

  Widget _figure(IconData icon, String text, {Color color = Palette.text}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _figureStyle(color)),
      ),
    ],
  );

  // ---------------------------------------------------------------- over the view

  /// The camera choice (when the camera is the big view), the recording or patrol state, the
  /// e-stop, a missing controller and the last message.
  Widget _notices(bool mapMain) {
    final status = _statusPill();
    final cameras = _cameras;
    final camera = _camera;
    final language = s.settings.language;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!mapMain && cameras.length > 1 && camera != null)
          Padding(
            key: const ValueKey('cameras'),
            padding: const EdgeInsets.only(bottom: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Segments<String>(
                height: 32,
                fontSize: cameras.length > 5 ? 10 : 11,
                padding: cameras.length > 5 ? 7 : 10,
                minWidth: cameras.length > 5 ? 34 : 44,
                segments: [
                  for (final c in cameras)
                    Segment(
                      c.id,
                      c.label(language),
                      color: Palette.text,
                      icon: c.panorama
                          ? Icons.panorama_horizontal_rounded
                          : (c.thermal ? Icons.local_fire_department_rounded : null),
                    ),
                ],
                selected: camera.id,
                onSelect: _pickCamera,
              ),
            ),
          ),
        if (!s.sticks.any(s.settings))
          IgnorePointer(
            key: const ValueKey('no-gamepad'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToastView(
                toast: Toast(
                  s.t(s.settings.controller == Controller.g12 ? 'no_h12' : 'no_gamepad'),
                  color: Palette.caution,
                  icon: Icons.videogame_asset_off_rounded,
                ),
              ),
            ),
          ),
        if (status != null)
          IgnorePointer(
            key: const ValueKey('status'),
            child: Padding(padding: const EdgeInsets.only(bottom: 8), child: status),
          ),
        if (client.state.estop)
          Padding(
            key: const ValueKey('estop'),
            padding: const EdgeInsets.only(bottom: 8),
            child: _estopBanner(),
          ),
        IgnorePointer(
          key: const ValueKey('toast'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            // in from above, out the same way
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            child: _toast == null
                ? const SizedBox.shrink()
                : ToastView(key: ValueKey(_toast), toast: _toast!),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- the rail and its drawer

  /// STOP, the robot's four basic actions and More, in a see-through column.
  Widget _rail() {
    final basic = _basicActions;
    final more = _moreActions;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    return Container(
      decoration: _glassBox(20),
      child: LayoutBuilder(
        builder: (context, box) {
          // the tiles share what STOP leaves, 30 to 46 px each
          const stop = 50.0, pad = 7.0, gap = 4.0;
          final count = basic.length + (more.isEmpty ? 0 : 1);
          final room = box.maxHeight - 2 * pad - 2 - stop - 8 - gap * math.max(0, count - 1);
          final tile = count == 0 ? 40.0 : (room / count).clamp(30.0, 46.0);
          // STOP stays outside the scrolling tiles: a finger that slides on it must not scroll
          return Column(
            children: [
              const SizedBox(height: pad),
              EStopButton(engaged: client.state.estop, onPressed: _estop, size: stop),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: pad),
                  child: Column(
                    children: [
                      for (final (i, action) in basic.indexed) ...[
                        if (i > 0) const SizedBox(height: gap),
                        Tile(
                          icon: action.icon,
                          label: action.label(language),
                          width: 56,
                          height: tile,
                          framed: false,
                          busy: _busy.contains(action.name),
                          onPressed: connected ? () => _runAction(action) : null,
                        ),
                      ],
                      if (more.isNotEmpty) ...[
                        if (basic.isNotEmpty) const SizedBox(height: gap),
                        Tile(
                          icon: _actionsOpen ? Icons.close_rounded : Icons.apps_rounded,
                          label: s.t(_actionsOpen ? 'close' : 'actions_more'),
                          width: 56,
                          height: tile,
                          framed: false,
                          active: _actionsOpen,
                          tint: Palette.auto,
                          onPressed: () => setState(() => _actionsOpen = !_actionsOpen),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Every action of the robot, in its groups (gait, posture, ...), three to a row.
  Widget _actionDrawer() {
    final groups = _moreActions;
    final basic = _basicActions;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    // three to a row, filling the drawer
    Widget grid(List<RobotAction> actions) => LayoutBuilder(
      builder: (context, box) {
        final tileWidth = ((box.maxWidth - 2 * 6) / 3).floorToDouble();
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final action in actions)
              Tile(
                icon: action.icon,
                label: action.label(language),
                width: tileWidth,
                height: 54,
                busy: _busy.contains(action.name),
                onPressed: connected
                    ? () {
                        setState(() => _actionsOpen = false);
                        _runAction(action);
                      }
                    : null,
              ),
          ],
        );
      },
    );
    return Container(
      decoration: _glassBox(20).copyWith(
        color: const Color(0xFF0B1216).withValues(alpha: math.max(0.85, s.settings.panelOpacity)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.t('actions_title'), style: Txt.title.copyWith(fontSize: 16)),
                ),
                IconButton(
                  onPressed: () => setState(() => _actionsOpen = false),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
              children: [
                if (basic.isNotEmpty) ...[_groupTitle(s.t('group_basic')), grid(basic)],
                for (final (id, actions) in groups) ...[
                  _groupTitle(_groupLabel(id)),
                  grid(actions),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 0, 6),
    child: Text(text.toUpperCase(), style: Txt.micro),
  );

  String _groupLabel(String id) {
    final label = s.t('group_$id');
    return label == 'group_$id' ? id.replaceAll('_', ' ') : label;
  }

  // ---------------------------------------------------------------- the bottom bar

  /// AUTO / REMOTE on the left, the speed on the right, and in the middle only the tools that
  /// apply now: recording a route (finish, stop point, PTZ pose, tags), a patrol under way (pause
  /// or resume, end), else record, tags, localize, routes, start; and the inspection page.
  Widget _bottomBar() {
    final state = client.state;
    final welcome = client.welcome;
    bool has(String command) => welcome?.has(command) ?? false;
    bool busy(String command) => _busy.contains(command);
    final recording = state.recording;
    final paused = state.navPaused;
    final patrolling = !_idleNav.contains(state.nav) || paused;
    final inspection = inspectionLook(state.inspection);
    Widget tool(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      Color tint = Palette.text,
      bool active = false,
      bool isBusy = false,
    }) => Tile(
      icon: icon,
      label: label,
      onPressed: onPressed,
      tint: tint,
      active: active,
      busy: isBusy,
      width: 50,
      height: 42,
      framed: false,
    );

    final tools = <Widget>[
      if (recording) ...[
        if (has('record_stop'))
          tool(
            Icons.stop_circle_rounded,
            s.t('act_finish'),
            _toggleRecording,
            tint: Palette.stop,
            active: true,
            isBusy: busy('record_stop'),
          ),
        if (has('mark_stop'))
          tool(
            Icons.add_location_alt_rounded,
            s.t('act_stop_point'),
            _markStop,
            tint: Palette.caution,
            isBusy: busy('mark_stop'),
          ),
        if (_profile.hasPtz && has('ptz_add_pose'))
          tool(
            Icons.add_a_photo_rounded,
            s.t('act_ptz_pose'),
            _addPtzPose,
            tint: Palette.auto,
            isBusy: busy('ptz_add_pose'),
          ),
        if (has('record_tags'))
          tool(
            Icons.qr_code_2_rounded,
            s.t('act_tags'),
            () => _run('record_tags', label: s.t('tags_recorded')),
            isBusy: busy('record_tags'),
          ),
      ] else if (patrolling) ...[
        if (has('nav_pause'))
          tool(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            s.t(paused ? 'act_resume' : 'act_pause'),
            _navPrimary,
            tint: Palette.auto,
            active: !paused,
            isBusy: busy('nav_pause') || busy('nav_resume'),
          ),
        if (has('nav_stop'))
          tool(
            Icons.stop_rounded,
            s.t('act_end'),
            () => _run('nav_stop', label: s.t('nav_ended')),
            isBusy: busy('nav_stop'),
          ),
      ] else ...[
        if (has('record_start'))
          tool(
            Icons.fiber_manual_record_rounded,
            s.t('act_record'),
            _toggleRecording,
            tint: Palette.stop,
            isBusy: busy('record_start'),
          ),
        if (has('record_tags'))
          tool(
            Icons.qr_code_2_rounded,
            s.t('act_tags'),
            () => _run('record_tags', label: s.t('tags_recorded')),
            isBusy: busy('record_tags'),
          ),
        if (has('localize'))
          tool(
            Icons.my_location_rounded,
            s.t('act_localize'),
            () => _run('localize', label: s.t('localized')),
            isBusy: busy('localize'),
          ),
        if (has('list_routes') && has('load_route'))
          tool(Icons.route_rounded, s.t('act_routes'), _openRoutes),
        if (has('nav_start'))
          tool(
            Icons.play_arrow_rounded,
            s.t('act_start'),
            _navPrimary,
            tint: Palette.auto,
            isBusy: busy('nav_start'),
          ),
      ],
      if (!recording && (has('inspection_set') || has('people_set') || has('nav_speed')))
        tool(inspection.icon, s.t('act_inspection'), _openPatrol, tint: inspection.color),
    ];

    Widget divider() => Container(
      width: 1,
      height: 26,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: Palette.line,
    );
    return Center(
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: _glassBox(26),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...tools,
              if (tools.isNotEmpty) divider(),
              tool(Icons.settings_rounded, s.t('act_settings'), _openSettings),
            ],
          ),
        ),
      ),
    );
  }

  /// Recording or patrol state, under the top bar.
  Widget? _statusPill() {
    final state = client.state;
    final since = _recordingSince;
    final String text;
    final Color color;
    final IconData icon;
    if (state.recording && since != null) {
      final elapsed = DateTime.now().difference(since);
      String two(int value) => value.toString().padLeft(2, '0');
      text = [
        '${s.t('rec')} ${two(elapsed.inMinutes)}:${two(elapsed.inSeconds % 60)}',
        if (_marks.isNotEmpty) s.t('stop_count', {'n': _marks.length}),
      ].join('  ·  ');
      color = Palette.stop;
      icon = Icons.fiber_manual_record_rounded;
    } else if (state.nav != 'NAV_INACTIVE') {
      final label = s.navLabel(state.nav);
      text = state.navMessage.isEmpty ? label : '$label  ·  ${state.navMessage}';
      color = switch (state.nav) {
        'FOLLOWING' || 'JOINING' || 'APPROACHING' || 'DWELLING' => Palette.auto,
        'GOAL_REACHED' => Palette.ok,
        'PAUSED' || 'NO_PATH' || 'TF_UNAVAILABLE' => Palette.caution,
        _ => Palette.stop,
      };
      icon = Icons.route_rounded;
    } else {
      return null;
    }
    return Glass(
      color: const Color(0xE60B1216),
      border: color.withValues(alpha: 0.5),
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: Txt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _estopBanner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(colors: [Color(0xF2D7262B), Color(0xF2FF4D4F)]),
        boxShadow: [BoxShadow(color: Palette.stop.withValues(alpha: 0.45), blurRadius: 18)],
      ),
      child: Row(
        children: [
          const Icon(Icons.pan_tool_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.t('estop_on'),
              style: Txt.label.copyWith(color: Colors.white),
              maxLines: 2,
            ),
          ),
          const SizedBox(width: 8),
          HoldButton(
            label: s.t('estop_release'),
            busy: _busy.contains('estop_release'),
            onHeld: () => _run('estop_release', label: s.t('estop_released')),
          ),
        ],
      ),
    );
  }

  Widget? _linkOverlay() {
    final name = client.welcome?.name ?? client.host;
    switch (client.status) {
      case LinkStatus.connected:
        return null;
      case LinkStatus.lost:
      case LinkStatus.connecting:
      case LinkStatus.idle:
        final text = client.status == LinkStatus.lost
            ? s.t('link_lost')
            : s.t('connecting_to', {'robot': name});
        return IgnorePointer(
          child: Center(
            child: Glass(
              color: const Color(0xE60B1216),
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Palette.caution),
                  ),
                  const SizedBox(width: 12),
                  Text(text, style: Txt.label),
                ],
              ),
            ),
          ),
        );
      case LinkStatus.denied:
      case LinkStatus.busy:
      case LinkStatus.unreachable:
        final (title, hint) = switch (client.status) {
          LinkStatus.denied => (s.t('denied'), s.t('denied_hint')),
          LinkStatus.busy => (s.t('busy'), client.statusDetail),
          _ => (s.t('unreachable'), s.t('unreachable_hint', {'host': client.host})),
        };
        // the picture blurred behind, the reason and the way on in front
        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: ColoredBox(
            color: const Color(0x99000000),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Glass(
                  color: const Color(0xF20B1216),
                  radius: 22,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.wifi_off_rounded, color: Palette.caution, size: 26),
                      const SizedBox(height: 10),
                      Text(title, style: Txt.title),
                      if (hint.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(hint, style: Txt.body.copyWith(color: Palette.muted)),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(onPressed: _exit, child: Text(s.t('disconnect'))),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(shape: const StadiumBorder()),
                            onPressed: client.retry,
                            child: Text(s.t('retry')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    }
  }
}

/// The camera or the map, full screen or as the small framed box that swaps them on tap.
///
/// The same widget in both places, so a view keeps its state (the decoded video) when moved.
class _ViewBox extends StatelessWidget {
  const _ViewBox({required this.child, this.onTap});

  final Widget child;

  /// Set for the small box.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final small = onTap != null;
    final radius = BorderRadius.circular(small ? 14 : 0);
    final frame = Border.all(color: Colors.white.withValues(alpha: 0.35));
    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: radius, border: small ? frame : null),
        child: ClipRRect(
          borderRadius: radius,
          clipBehavior: small ? Clip.antiAlias : Clip.none,
          // the video and the map repaint on their own, not with the controls over them
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// Press and hold to confirm (releasing the e-stop must be deliberate).
class HoldButton extends StatefulWidget {
  const HoldButton({super.key, required this.label, required this.onHeld, this.busy = false});

  final String label;
  final VoidCallback onHeld;
  final bool busy;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            HapticFeedback.mediumImpact();
            widget.onHeld();
            _hold.value = 0;
          }
        });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.busy ? null : (_) => _hold.forward(),
      onTapUp: (_) => _hold.reverse(),
      onTapCancel: () => _hold.reverse(),
      child: AnimatedBuilder(
        animation: _hold,
        builder: (context, child) => Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            gradient: LinearGradient(
              colors: const [Colors.white, Colors.white, Color(0x33FFFFFF), Color(0x33FFFFFF)],
              stops: [0, _hold.value, _hold.value, 1],
            ),
            border: Border.all(color: Colors.white),
          ),
          child: widget.busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Palette.stop),
                )
              : Text(
                  widget.label,
                  style: Txt.label.copyWith(color: _hold.value > 0.5 ? Palette.stop : Colors.white),
                ),
        ),
      ),
    );
  }
}
