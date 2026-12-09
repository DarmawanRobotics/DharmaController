import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../l10n/l10n.dart' show categoryLabel;
import '../../l10n/layer_words.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../robots/robot_actions.dart';
import '../../theme/theme.dart';
import '../../widgets/map/map_viewport.dart';
import '../../widgets/toast.dart';
import 'battery_estimate.dart';
import 'field_size_control.dart';
import 'ptz_control.dart';
import 'rejected_scans.dart';
import 'robot_offer.dart';

/// Asks the driver: [title], [body] and the [action] that goes ahead; true when it may.
typedef Confirm = Future<bool> Function(String title, String body, String action);

/// What the driving screen does and remembers: the robot's commands and which are under way,
/// the message shown, the route being recorded, the streams asked for, and what the views show.
/// The screen and its widgets listen to it.
class DriveController extends ChangeNotifier {
  DriveController(this.s, {required this.confirm, Confirm? confirmLoss})
    : confirmLoss = confirmLoss ?? confirm {
    client.addListener(followClient);
    s.settings.addListener(syncStreams);
    s.video.addListener(syncStreams);
  }

  /// Navigation states in which no patrol is under way (Start shows instead of Pause).
  static const idleNav = {'NAV_INACTIVE', 'NO_PATH', 'PAUSED', 'GOAL_REACHED'};

  final Services s;

  /// Asks before an action that needs it (a dialog over the screen).
  final Confirm confirm;

  /// Asks before an action that loses something for good (drawn as the app's other deletions,
  /// in the stop colour); [confirm] when not given.
  final Confirm confirmLoss;

  TeleopClient get client => s.client;

  /// The robot's model, cameras and actions.
  late final offer = RobotOffer(s);

  /// The time the battery still lasts.
  final battery = BatteryEstimate();

  /// The pan-tilt-zoom camera's speeds.
  late final ptz = PtzControl(s);

  /// The protective field's size, in a panel beside the map ([toggleFieldSize]).
  late final fieldSize = FieldSizeControl(s);

  /// The commands under way.
  final Set<String> busy = {};

  /// The message shown now.
  Toast? toast;
  Timer? _toastTimer;

  /// The sticks were pushed and the robot already told so (taken over, or the patrol hint).
  bool hinted = false;
  bool _suspended = false;

  /// Pages and dialogs open over the screen; the sticks rest meanwhile.
  int covers = 0;

  /// Pages open over the screen (settings, sites and routes, patrol): the map is out of view,
  /// and the layers the robot offers are switched off meanwhile.
  int pages = 0;

  /// What the map shows, for both views and the buttons under the small one.
  final viewport = MapViewport();

  /// The drawer with every action of the robot is open.
  bool actionsOpen = false;

  /// Its advanced part (the robot's own raw commands) is open.
  bool advancedOpen = false;

  /// The gait menu (the robot's gaits and speed gears, apart from its actions) is open.
  bool gaitsOpen = false;

  /// The gait last switched to from this screen (the robot does not report its gait).
  String? lastGait;

  /// How far the big camera picture is pinched in (1: whole).
  double cameraZoom = 1;

  /// The route being recorded: since when, and the stop points marked in it.
  DateTime? recordingSince;
  final List<Offset> marks = [];

  /// The scans the mapper refused: the mapping pill warns for a while after their count rose.
  final rejectedScans = RejectedScans();

  /// Inspection findings already seen, so only a new one raises a toast.
  int? _seenReports;

  /// The docking state at the last telemetry, to tell when leaving the dock has ended.
  String _docking = 'idle';

  /// "Mulai & akhiri di dock" as the operator set it for the next start; null: as [fromDockDefault]
  /// says.
  bool? _fromDockSet;

  /// A patrol from the dock was seen running in this session (across a lost link too): its end
  /// is news.
  bool _dockPatrolRan = false;

  /// How the last patrol from the dock ended, while the notice of it shows.
  DockPatrol? dockPatrolEnd;
  Timer? _dockPatrolEndTimer;

  /// How long the notice of a patrol from the dock's end shows: long enough to read why it failed
  /// and to tap "Kembali ke dock".
  static const dockPatrolEndFor = Duration(seconds: 10);

  /// False once the screen is gone: what was under way then changes nothing any more.
  bool mounted = true;

  @override
  void dispose() {
    mounted = false;
    _toastTimer?.cancel();
    _dockPatrolEndTimer?.cancel();
    client.removeListener(followClient);
    s.settings.removeListener(syncStreams);
    s.video.removeListener(syncStreams);
    s.video.want(null, '');
    viewport.dispose();
    fieldSize.dispose();
    super.dispose();
  }

  /// Changes what the screen shows.
  void _update(VoidCallback change) {
    change();
    notifyListeners();
  }

  /// Opens or closes the drawer with every action of the robot (the gait menu and the panel of
  /// the field's size close).
  void toggleActions() => _update(() {
    actionsOpen = !actionsOpen;
    gaitsOpen = false;
    if (!actionsOpen) advancedOpen = false;
    fieldSize.close();
  });

  void closeActions() => _update(() {
    actionsOpen = false;
    advancedOpen = false;
  });

  /// Opens or closes the drawer's advanced part.
  void toggleAdvanced() => _update(() => advancedOpen = !advancedOpen);

  /// Opens or closes the gait menu (the actions drawer and the panel of the field's size close).
  void toggleGaits() => _update(() {
    gaitsOpen = !gaitsOpen;
    actionsOpen = false;
    advancedOpen = false;
    fieldSize.close();
  });

  void closeGaits() => _update(() => gaitsOpen = false);

  /// The big camera picture was pinched to [scale].
  void setCameraZoom(double scale) {
    if ((scale - cameraZoom).abs() > 0.05) _update(() => cameraZoom = scale);
  }

  /// Something the screen shows changed outside this class (the sticks).
  void refresh() => notifyListeners();

  /// The map is the big view: as the driver set it, and always while the panel of the field's
  /// size shows (the zones are what it changes).
  bool get mapMain => s.settings.mainView == 'map' || fieldSizeShown;

  /// A PTZ camera's picture is the big view.
  bool get ptzShown => !mapMain && (offer.camera?.ptz ?? false);

  /// The touch sticks drive: the phone is the controller (or a pad that is not there yet).
  bool get touchSticks => s.sticks.showTouch(s.settings);

  void togglePtzJoy() {
    if (!ptzShown && !ptz.joy) return;
    _update(() => ptz.joy = !ptz.joy);
    client.drive(0, 0, 0);
    ptz.stop();
    show(
      Toast(
        s.t(ptz.joy ? 'ptz_joy_on' : 'ptz_joy_off'),
        color: Palette.auto,
        icon: Icons.sports_esports_rounded,
      ),
    );
  }

  /// Follows the robot's recording flag, inspection findings and a patrol from the dock; a
  /// reconnect (no telemetry yet) changes nothing. A new session (the robot left, the app sent to
  /// the background, another robot) forgets the patrol from the dock seen and the toggle set; a
  /// lost link keeps them.
  void followClient() {
    syncStreams();
    final state = client.state;
    if (!client.isLive) _forgetDockPatrol();
    if (client.status != LinkStatus.connected || state.seq == 0) {
      _seenReports = null;
      rejectedScans.reset();
      return;
    }
    if (state.recording) {
      recordingSince ??= DateTime.now();
    } else {
      recordingSince = null;
    }
    rejectedScans.see(state.mapping, DateTime.now());
    _noticeFinding();
    _noticeUndocked();
    _followDockPatrol();
  }

  /// Leaving the dock has ended: the robot is the driver's again, say how to walk off. Not in a
  /// patrol from the dock: the robot goes on by itself.
  void _noticeUndocked() {
    final docking = client.state.docking?.state ?? 'idle';
    final was = _docking;
    _docking = docking;
    if (dockPatrol != null) return;
    if (was == 'undocking' && !const {'undocking', 'program', 'failed'}.contains(docking)) {
      show(
        Toast(s.t('dock_undocked_hint'), color: Palette.auto, icon: Icons.directions_walk_rounded),
        long: true,
      );
    }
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
    show(Toast(s.t('finding', {'what': what}), color: Palette.caution, icon: Icons.report_rounded));
  }

  /// Streams for the settings (here or on the settings page), the map's layers and the link. The
  /// camera comes over WebRTC when the robot offers it for this camera, and as JPEG frames only
  /// where WebRTC shows nothing: a camera it cannot play, and its gaps ([WebRtcVideo.needsJpeg]:
  /// after a failure until a frame plays again, and once an attempt has gone 2 s without one).
  /// The JPEG frames cost the robot an encoder and the bridge the sealing of every frame. The
  /// layers the robot offers are off while a page covers the map ([layerWishes]).
  void syncStreams() => syncStreamsOf(s, mapInView: pages == 0);

  /// [syncStreams] for the session of [s], with or without a drive screen: the start screen asks
  /// for the streams at the robot's welcome, so a robot without WebRTC gets the JPEG frames at
  /// once, not after the drive screen's first frame. [mapInView]: [layerWishes].
  static void syncStreamsOf(Services s, {bool mapInView = true}) {
    final settings = s.settings;
    final client = s.client;
    // the first camera before any choice, so the robot streams the default one; also instead of
    // a camera this robot does not have (one picked on the robot before), which would get neither
    // WebRTC nor JPEG frames of its own. The robot hears of it even when no stream changes.
    final cameras = RobotOffer(s).cameras;
    final renamed =
        cameras.isNotEmpty && client.isLive && !cameras.any((c) => c.id == client.cameraName);
    if (renamed) client.cameraName = cameras.first.id;
    final before = askedOf(client);
    // WebRTC carries each camera the robot names a path for (else its default camera only); the
    // others come as JPEG frames
    final onDefault = cameras.isEmpty || client.cameraName == cameras.first.id;
    final stream = client.welcome?.video;
    // a sealed session keeps the teleop password inside it: WebRTC only with the robot's own
    // video credentials, or with none when its MediaMTX needs none
    final target = settings.video && client.isLive && stream != null
        ? stream.target(
            camera: client.cameraName,
            isDefault: onDefault,
            teleopHost: client.host,
            teleopToken: client.token,
            protocol: client.protocol,
          )
        : null;
    if (target == null) {
      s.video.want(null, '');
    } else {
      s.video.want(target.endpoint, target.token, user: target.user, camera: client.cameraName);
    }
    // none before the robot's welcome says whether WebRTC carries the camera: the hello of a
    // session (a retry and a resume too) asks for none, the selection after the welcome for those
    // needed; the hellos while the link is lost keep what the session asked for
    final jpeg = settings.video && client.isLive && (target == null || s.video.needsJpeg);
    final webrtc = target != null;
    final (lidar, map, field) = layerWishes(s, mapInView: mapInView);
    if (client.cameraEnabled != jpeg ||
        client.videoEnabled != webrtc ||
        client.lidarEnabled != lidar ||
        client.mapEnabled != map ||
        client.fieldEnabled != field ||
        client.cameraFps != settings.cameraFps) {
      client.setStreams(
        camera: jpeg,
        video: webrtc,
        lidar: lidar,
        map: map,
        field: field,
        fps: settings.cameraFps,
      );
    } else if (renamed && askedOf(client) == before) {
      // no stream changed, here nor in the video's listeners meanwhile (the video starting calls
      // this again): the same streams go out with the camera
      client.setStreams();
    }
  }

  /// What [client] asks of the robot's streams now, to tell whether a change sent a selection.
  static Object askedOf(TeleopClient client) => (
    client.cameraEnabled,
    client.videoEnabled,
    client.lidarEnabled,
    client.mapEnabled,
    client.fieldEnabled,
    client.cameraFps,
  );

  /// What the map's layers ask of the robot: the live scan, the map and the field view.
  ///
  /// The live scan follows the display setting as it always did; on a robot that offers it as a
  /// layer also its toggle, and it is off while the map is out of view ([mapInView] false: a page
  /// over the drive screen). The map and the field view follow their toggles and [mapInView]; the
  /// client asks for them only from a robot that offers them ([TeleopClient.layers]). The app in
  /// the background ends the session, which switches them all off on the robot by itself.
  static (bool lidar, bool map, bool field) layerWishes(Services s, {bool mapInView = true}) {
    final settings = s.settings;
    final robot = settings.robot.id;
    bool wanted(String layer) => mapInView && settings.layerOn(robot, layer);
    final lidarLayer = s.client.layers?.contains(Layers.lidar) ?? false;
    return (
      settings.lidar && (!lidarLayer || wanted(Layers.lidar)),
      wanted(Layers.map),
      wanted(Layers.field),
    );
  }

  /// The toggles of the map's layers, in their order (Peta, LiDAR, Field): the layers the robot
  /// offers in its welcome (none from an older bridge, nor in a v1 session), the live scan only
  /// while the display setting shows lidar points at all.
  List<String> get layerToggles {
    final offered = client.welcome == null ? null : client.layers;
    if (offered == null) return const [];
    return [
      for (final layer in Layers.all)
        if (offered.contains(layer) && (layer != Layers.lidar || s.settings.lidar)) layer,
    ];
  }

  /// The map of this robot shows [layer] ([AppSettings.layerOn]).
  bool layerOn(String layer) => s.settings.layerOn(s.settings.robot.id, layer);

  /// Switches [layer] on or off on this robot's map; the robot hears of it at once.
  void toggleLayer(String layer) {
    HapticFeedback.selectionClick();
    s.settings.setLayer(s.settings.robot.id, layer, !layerOn(layer));
  }

  /// The note on the toggles: the first layer switched on that the robot says waits or is
  /// unavailable (the state's `layers`), and why, in words; null while none does.
  String? get layerNote {
    for (final layer in layerToggles) {
      final status = client.state.layers[layer];
      if (status == null || !status.pending || !layerOn(layer)) continue;
      final text = s.t(status.state == 'waiting' ? 'layer_waiting' : 'layer_unavailable', {
        'layer': s.t('layer_$layer'),
      });
      return status.reason.isEmpty ? text : '$text: ${layerReasonText(s.t, status.reason)}';
    }
    return null;
  }

  /// The robot offers its field view and the driver wants it on this robot's map: the map draws
  /// the field and a banner says what it does.
  bool get fieldShown => layerToggles.contains(Layers.field) && layerOn(Layers.field);

  /// The robot's own charging program has the robot: its field is off, and the map draws none of
  /// the field view it may still send.
  bool get fieldResting => client.state.dockLocked;

  /// The robot takes `field_size` and offers its field view: the control beside the Field toggle
  /// opens the panel of the field's size. Without it nothing of the field's size shows.
  bool get offersFieldSize =>
      layerToggles.contains(Layers.field) && (client.welcome?.has('field_size') ?? false);

  /// The panel of the field's size shows: open, on a robot that offers it.
  bool get fieldSizeShown => fieldSize.open && offersFieldSize;

  /// Opens the panel of the field's size beside the map, or closes it. It is no page: the map
  /// stays in view (the big one meanwhile) and its layers stay on; opening it switches the Field
  /// layer on and closes the drawers.
  void toggleFieldSize() {
    if (fieldSize.open) {
      closeFieldSize();
      return;
    }
    if (!offersFieldSize) return;
    HapticFeedback.selectionClick();
    if (!layerOn(Layers.field)) s.settings.setLayer(s.settings.robot.id, Layers.field, true);
    _update(() {
      actionsOpen = false;
      advancedOpen = false;
      gaitsOpen = false;
      fieldSize.show();
    });
  }

  /// Closes the panel of the field's size (its close button, Back).
  void closeFieldSize() => _update(fieldSize.close);

  /// Runs [name] and shows how it ended; [busyAs]: the name it is busy under (the robot action
  /// a `robot_command` carries), else [name]. [stateShows]: whether the robot's state shows
  /// what [name] started; an answer lost with the link (a failure made here, not the robot's) is
  /// then no failure to tell.
  Future<CommandResult> run(
    String name, {
    Map<String, Object?> args = const {},
    String? label,
    bool quiet = false,
    String? busyAs,
    bool Function()? stateShows,
  }) async {
    final key = busyAs ?? name;
    _update(() => busy.add(key));
    final result = await client.command(name, args);
    if (!mounted) return result;
    _update(() => busy.remove(key));
    // dropped by what came after it (a release by a STOP): the STOP's own toast stays
    if (result.cancelled) return result;
    // the answer went with the link, and the state says it runs: the state is what counts
    if (!result.ok && !result.fromRobot && (stateShows?.call() ?? false)) return result;
    if (!result.ok || !quiet) {
      final text = label ?? name;
      show(
        result.ok
            ? Toast(text, color: Palette.ok, icon: Icons.check_circle_rounded)
            : Toast(
                '$text: ${result.message.isEmpty ? s.t('failed') : s.refusal(result.message)}',
                color: Palette.stop,
                icon: Icons.error_rounded,
              ),
      );
    }
    return result;
  }

  /// Holding the trip panel: the robot starts its trip meter again from zero.
  void resetTrip() {
    HapticFeedback.mediumImpact();
    run('trip_reset', label: s.t('trip_reset'));
  }

  /// STOP from the screen, a key, a gamepad or a keyboard ([source]): the stop goes out first,
  /// then the haptic and the toast.
  void estop(StopSource source) {
    final result = client.estop(source: source);
    HapticFeedback.heavyImpact();
    show(Toast(s.t('estop_sent'), color: Palette.stop, icon: Icons.pan_tool_rounded));
    result.then((result) {
      if (mounted && !result.ok) {
        show(Toast('E-stop: ${result.message}', color: Palette.stop, icon: Icons.error_rounded));
      }
    });
  }

  /// The robot's own docking or charging program has the robot: the sticks, AUTO / REMOTE,
  /// starting or resuming a patrol and the robot actions are off. STOP (which aborts that
  /// program), pausing or ending a patrol and the charging commands still go out.
  bool get dockLocked => client.state.dockLocked;

  /// The robot actions that still go out while [dockLocked]: the motor stop and the robot's own
  /// dock, undock and charge commands. Every other one moves the robot or takes it over.
  static const _whileDocked = {'emergency_stop', 'dock', 'undock', 'charge', 'exit_charge'};

  /// Whether [action] waits now: the robot's own charging program has the robot, and [action]
  /// is not one of the few that still go out.
  bool waits(RobotAction action) => dockLocked && !_whileDocked.contains(action.name);

  /// Says why a command waits: the robot's own docking program has the robot.
  void _sayDockLocked() =>
      show(Toast(s.t('dock_locked_hint'), color: Palette.caution, icon: Icons.lock_rounded));

  void setMode(String mode) {
    if (busy.contains('set_mode')) return;
    if (dockLocked) {
      _sayDockLocked();
      return;
    }
    // AUTO asked for with a stick pushed: the sticks do not take the robot straight back
    if (mode == 'auto') hinted = true;
    run('set_mode', args: {'mode': mode}, label: mode.toUpperCase(), quiet: true);
  }

  /// Obstacle avoidance is off in REMOTE (`remote_avoidance off`): the robot reports its
  /// protective field `off` while in REMOTE. The bridge turns it on again when the session ends.
  bool get avoidanceOff => client.state.remote && client.state.field == 'off';

  /// Turns obstacle avoidance in REMOTE on or off; off only after the driver confirmed it.
  Future<void> setAvoidance(bool on) async {
    if (busy.contains('remote_avoidance')) return;
    if (!on) {
      final ok = await confirm(s.t('avoid_off_title'), s.t('avoid_off_body'), s.t('avoid_off'));
      if (!ok || !mounted) return;
    }
    await run(
      'remote_avoidance',
      args: {'on': on},
      label: s.t(on ? 'avoid_on_done' : 'avoid_off_done'),
    );
  }

  void setGear(int gear) {
    final next = math.min(3, math.max(1, gear));
    if (next == s.settings.gear) return;
    HapticFeedback.selectionClick();
    s.settings.update(gear: next);
    show(
      Toast(s.t('speed_toast', {'n': next, 'name': s.t('speed_$next')}), icon: Icons.speed_rounded),
    );
  }

  void swapViews() {
    HapticFeedback.selectionClick();
    s.settings.update(mainView: s.settings.mainView == 'map' ? 'camera' : 'map');
  }

  Future<void> toggleRecording() async {
    if (client.state.recording) {
      await run('record_stop', label: s.t('record_saved'));
      return;
    }
    final result = await run('record_start', label: s.t('record_started'));
    if (!result.ok || !mounted) return;
    // a fresh route: the map shows only what this recording covers
    _update(() {
      recordingSince = DateTime.now();
      marks.clear();
      client.clearTrail();
    });
  }

  /// Switches to camera [id]. The robot hears of it once, with the streams the new camera needs:
  /// none of its JPEG frames while its WebRTC may still play in time.
  void pickCamera(String id) {
    if (id == client.cameraName) return;
    final before = askedOf(client);
    client.cameraName = id; // goes out with the streams syncStreams asks for
    syncStreams();
    // no stream changed, so syncStreams sent nothing: the same ones go out with the new camera
    if (askedOf(client) == before) client.setStreams();
  }

  /// Takes the PTZ camera's pose into the route being recorded, at the robot's place now.
  Future<void> addPtzPose() async {
    final result = await run('ptz_add_pose', label: s.t('ptz_pose_added'), quiet: true);
    if (result.ok && mounted) {
      final n = client.state.ptz?.poses;
      show(
        Toast(
          n == null ? s.t('ptz_pose_added') : '${s.t('ptz_pose_added')} ($n)',
          color: Palette.auto,
          icon: Icons.add_a_photo_rounded,
        ),
      );
    }
  }

  Future<void> markStop() async {
    final pose = client.state.pose;
    final dwell = s.settings.stopDwell;
    final result = await run(
      'mark_stop',
      args: {'dwell': dwell},
      label: s.t('stop_marked', {'s': dwell.round()}),
    );
    if (result.ok && pose != null && mounted) _update(() => marks.add(Offset(pose.x, pose.y)));
  }

  /// Start, pause or resume the patrol; starting or resuming hands the robot to AUTO first.
  /// Starting with "Mulai & akhiri di dock" on runs a patrol from the dock (`dock_patrol`)
  /// instead of the route alone (`nav_start`). While a patrol from the dock runs nothing starts:
  /// its pause and resume go while its route runs.
  Future<void> navPrimary() async {
    final state = client.state;
    final starting = state.navPaused || idleNav.contains(state.nav);
    // as the operator saw it at the tap, whatever the state does while AUTO is asked for
    final fromDock = this.fromDock;
    final patrol = dockPatrol;
    if (patrol != null && (patrol.phase != 'patrolling' || (starting && !state.navPaused))) {
      show(
        Toast(s.t('site_busy_dock_patrol'), color: Palette.caution, icon: Icons.ev_station_rounded),
      );
      return;
    }
    // the robot's own charging program has the robot: no start or resume (a pause still goes)
    if (starting && dockLocked) {
      _sayDockLocked();
      return;
    }
    if (starting && state.remote) {
      // the patrol drives: hand the robot to the navigation first
      final handed = await run('set_mode', args: {'mode': 'auto'}, label: 'AUTO', quiet: true);
      if (!handed.ok || !mounted) return;
      if (dockLocked) {
        _sayDockLocked();
        return;
      }
    }
    if (state.navPaused) {
      await run('nav_resume', label: s.t('nav_resumed'));
    } else if (!idleNav.contains(state.nav)) {
      await run('nav_pause', label: s.t('nav_paused'));
    } else {
      // the bridge runs the whole patrol from the dock itself; after a lost link its state tells
      // where it is, never this answer
      final result = fromDock
          ? await run(
              'dock_patrol',
              label: s.t('dock_patrol_started'),
              stateShows: () => client.state.dockPatrolRunning,
            )
          : await run('nav_start', label: s.t('nav_started'));
      // the toggle was set for this start only
      if (result.ok && mounted && _fromDockSet != null) _update(() => _fromDockSet = null);
    }
  }

  void runRobotAction(String name) {
    final commands = client.welcome?.robotCommands ?? const <String>[];
    if (commands.contains(name)) runAction(robotAction(name));
  }

  /// Runs a robot driver command: as `robot_command {name}` when the robot offers that, else by
  /// its bare name (the bridge takes both).
  Future<void> runAction(RobotAction action) async {
    if (waits(action)) {
      _sayDockLocked();
      return;
    }
    final label = action.label(s.settings.language);
    if (action.confirm) {
      final ok = await confirm(
        s.t('confirm_action', {'action': label}),
        s.t(leavesNavigation.contains(action.name) ? 'confirm_dock_body' : 'confirm_action_body'),
        s.t('run'),
      );
      if (!ok || !mounted) return;
      // the robot's own charging program may have taken the robot while the dialog was open
      if (waits(action)) {
        _sayDockLocked();
        return;
      }
    }
    final result = client.welcome?.has('robot_command') ?? false
        ? await run('robot_command', args: {'name': action.name}, label: label, busyAs: action.name)
        : await run(action.name, label: label);
    // the gait menu lights the gait switched to last
    if (result.ok && action.gait != null && mounted) _update(() => lastGait = action.name);
  }

  /// The robot offers charging from the site's charging point.
  bool get offersDocking => client.welcome?.has('dock_start') ?? false;

  /// Charging: `dock_start` (drive to the charging point, turn to its heading, start the robot's
  /// own charging program), `dock_stop` (the robot's own program leaves the dock) or
  /// `dock_cancel`; each after the driver confirmed it.
  Future<void> dock(String command) async {
    if (busy.contains(command)) return;
    final key = switch (command) {
      'dock_start' => 'dock_start',
      'dock_stop' => 'dock_stop',
      _ => 'dock_cancel',
    };
    final ok = await confirm(s.t('${key}_title'), s.t('${key}_body'), s.t(key));
    if (!ok || !mounted) return;
    await run(key, label: s.t('${key}_done'));
  }

  /// The robot runs a patrol from the dock itself (`dock_patrol`, offered while its docking
  /// runs). Without it the handheld starts patrols as before and shows nothing of one.
  bool get offersDockPatrol => client.welcome?.has('dock_patrol') ?? false;

  /// The patrol from the dock running now, when the robot offers it; null otherwise (also when
  /// the state shows only how the last one ended).
  DockPatrol? get dockPatrol {
    final patrol = client.state.dockPatrol;
    return offersDockPatrol && patrol != null && patrol.running ? patrol : null;
  }

  /// "Mulai & akhiri di dock" until the operator sets it: on while the robot rests on the dock
  /// (docked, or charging).
  bool get fromDockDefault {
    final docking = client.state.docking;
    return docking != null && (docking.state == 'docked' || docking.charging == true);
  }

  /// Start runs a patrol from the dock: the toggle as the operator set it for the next start, else
  /// [fromDockDefault]; never when the robot does not offer it.
  bool get fromDock => offersDockPatrol && (_fromDockSet ?? fromDockDefault);

  /// A tap on the toggle: the other way, for the next start only.
  void toggleFromDock() {
    if (!offersDockPatrol) return;
    HapticFeedback.selectionClick();
    _update(() => _fromDockSet = !fromDock);
  }

  /// After a patrol from the dock failed or was cancelled the robot stands where it was: back to
  /// the dock (`dock_start`), asked first like the drawer's Dock. The notice goes.
  Future<void> dockAgain() async {
    _showDockPatrolEnd(null);
    await dock('dock_start');
  }

  /// Follows a patrol from the dock: a patrol under way spends the toggle and takes the place of
  /// the last one's notice; its end shows once, when this session saw it run (a lost link in
  /// between too). The state keeps the last one until the next, so an end phase the session did
  /// not see coming is no news.
  void _followDockPatrol() {
    final state = client.state;
    // a patrol runs (from the dock or not): the toggle was for its start
    final patrolling = !idleNav.contains(state.nav) || state.navPaused || state.dockPatrolRunning;
    if (patrolling && _fromDockSet != null) _update(() => _fromDockSet = null);
    final patrol = offersDockPatrol ? state.dockPatrol : null;
    if (patrol == null) {
      _dockPatrolRan = false;
    } else if (patrol.running) {
      _dockPatrolRan = true;
      if (dockPatrolEnd != null) _showDockPatrolEnd(null);
    } else if (patrol.ended && _dockPatrolRan) {
      _dockPatrolRan = false;
      HapticFeedback.mediumImpact();
      _showDockPatrolEnd(patrol);
    }
  }

  /// A new session: nothing seen of a patrol from the dock, the toggle as the robot's state says.
  void _forgetDockPatrol() {
    _dockPatrolRan = false;
    if (_fromDockSet != null) _update(() => _fromDockSet = null);
    if (dockPatrolEnd != null) _showDockPatrolEnd(null);
  }

  /// Shows how a patrol from the dock ended for [dockPatrolEndFor]; null takes the notice away.
  void _showDockPatrolEnd(DockPatrol? end) {
    _dockPatrolEndTimer?.cancel();
    _dockPatrolEndTimer = end == null
        ? null
        : Timer(dockPatrolEndFor, () {
            if (mounted) _update(() => dockPatrolEnd = null);
          });
    _update(() => dockPatrolEnd = end);
  }

  void show(Toast toast, {bool long = false}) {
    _toastTimer?.cancel();
    _update(() => this.toast = toast);
    // a failure or a warning stays long enough to read
    long = long || toast.color == Palette.stop || toast.color == Palette.caution;
    _toastTimer = Timer(Duration(milliseconds: long ? 6000 : 2400), () {
      if (mounted) _update(() => this.toast = null);
    });
  }

  /// Runs [open] (a page or a dialog over this screen) with the sticks at rest until it closes.
  /// A [page] hides the map until it closes: the layers the robot offers are off meanwhile.
  Future<T> cover<T>(Future<T> Function() open, {bool page = false}) async {
    covers++;
    if (page) {
      pages++;
      syncStreams();
    }
    client.drive(0, 0, 0);
    try {
      return await open();
    } finally {
      covers--;
      if (page) {
        pages--;
        if (mounted) syncStreams();
      }
    }
  }

  /// The app lost the focus (the notification shade, a system dialog) or left the screen: the
  /// sticks' and buttons' events stop coming, so what they last read must not drive on.
  void rest() {
    s.gamepad.rest();
    s.sticks.rest();
    client.drive(0, 0, 0);
  }

  /// The app went to the background: let the robot go rather than hold a session.
  void suspend() {
    rest();
    if (client.status == LinkStatus.idle) return;
    _suspended = true;
    client.disconnect();
  }

  void resume() {
    if (!_suspended) return;
    _suspended = false;
    client.retry();
  }
}
