import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../theme/theme.dart';
import '../../widgets/build_probe.dart';
import '../../widgets/camera/camera_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/map/map_view.dart';
import '../../widgets/ptz_pad.dart';
import '../../widgets/select.dart';
import '../../widgets/touch_stick.dart';
import '../patrol/patrol_screen.dart';
import '../routes/routes_screen.dart';
import '../settings/settings_screen.dart';
import 'drive_controller.dart';
import 'drive_input.dart';
import 'drive_layout.dart';
import 'site_watch.dart';
import 'widgets/action_drawer.dart';
import 'widgets/action_rail.dart';
import 'widgets/gait_menu.dart';
import 'widgets/bottom_bar.dart';
import 'widgets/camera_badges.dart';
import 'widgets/field_size_panel.dart';
import 'widgets/info_strip.dart';
import 'widgets/layer_toggles.dart';
import 'widgets/link_overlay.dart';
import 'widgets/notices.dart';
import 'widgets/status_bar.dart';
import 'widgets/view_box.dart';
import 'widgets/view_buttons.dart';
import 'widgets/zoom_figures.dart';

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
  Services get s => widget.services;
  TeleopClient get client => widget.services.client;

  /// What the screen does and remembers: commands, messages, the recording, the views.
  late final DriveController c = DriveController(
    widget.services,
    confirm: _confirm,
    confirmLoss: _confirmLoss,
  );

  /// The sticks, buttons and keys.
  late final _input = DriveInput(c);
  late final AppLifecycleListener _lifecycle;

  /// Forgets the old site's trail, scans and route when the active site changes.
  late final SiteWatch _siteWatch;

  /// The screen is built again for these, not for every state of the robot (ten a second): the
  /// parts that show the robot listen to it themselves, the bars only to what they show.
  late final Selected<Object?> _shape;
  late final Selected<Object?> _top;
  late final Selected<Object?> _bottom;

  /// The rail (STOP and the robot's actions) follows the screen and the robot as it always did.
  late final Listenable _rail;

  /// The buttons under the small view turn the compass with the robot.
  late final Listenable _viewButtons;

  /// The toggles of the map's layers, built again when what they show changes: the layers the
  /// robot offers, which are on, the note of one that waits, the control of the field's size.
  late final Selected<Object?> _layers;

  /// The notices follow the robot and the field view, which comes on its own.
  late final Listenable _notices;

  /// The gait menu and the actions drawer are built while open and while they slide shut; closed,
  /// they are not there at all.
  bool _gaitsShown = false;
  bool _actionsShown = false;

  @override
  void initState() {
    super.initState();
    _siteWatch = SiteWatch(client);
    _shape = Selected(Listenable.merge([client, s.gamepad, s.skydroid]), _layoutPick);
    _top = Selected(client, () => StatusBar.pick(c));
    _bottom = Selected(client, () => BottomBar.pick(c));
    _rail = Listenable.merge([c, client]);
    _viewButtons = Listenable.merge([c.viewport, client]);
    _layers = Selected(
      Listenable.merge([client, s.settings, c.fieldSize]),
      () => LayerToggles.pick(c),
    );
    _notices = Listenable.merge([client, client.fieldView]);
    _input.start();
    _lifecycle = AppLifecycleListener(onInactive: c.rest, onPause: c.suspend, onResume: c.resume);
    // after the first frame: setting the streams notifies the screens below while this one builds
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.followClient();
    });
  }

  @override
  void dispose() {
    _siteWatch.dispose();
    _shape.dispose();
    _top.dispose();
    _bottom.dispose();
    _layers.dispose();
    _input.stop();
    _lifecycle.dispose();
    c.dispose();
    super.dispose();
  }

  /// A page over the screen: the map is out of view until it closes, and the layers the robot
  /// offers are off meanwhile.
  Future<void> _push(Widget page) => c.cover(
    () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page)),
    page: true,
  );

  Future<void> _openSettings() => _push(SettingsScreen(services: s, onLeave: _leave));

  Future<void> _openRoutes() => _push(RoutesScreen(services: s, onRun: c.run, onToast: c.show));

  Future<void> _openPatrol() =>
      _push(PatrolScreen(client: client, language: s.settings.language, onRun: c.run));

  /// Asks before a command (dock, undock, obstacle avoidance off, leaving): Batal on the left,
  /// the action on the right, both a glove's height. The STOP never asks.
  Future<bool> _confirm(String title, String body, String action) => c.cover(
    () => confirmAction(
      context,
      title: title,
      body: body,
      action: action,
      cancel: s.t('cancel'),
      actionKey: const ValueKey('drive-confirm'),
    ),
  );

  /// The same before a step that loses something for good (the map since the last save): drawn
  /// as the app's deletions are, in the stop colour.
  Future<bool> _confirmLoss(String title, String body, String action) => c.cover(
    () => confirmAction(
      context,
      title: title,
      body: body,
      action: action,
      cancel: s.t('cancel'),
      destructive: true,
      icon: Icons.delete_outline_rounded,
      actionKey: const ValueKey('drive-confirm'),
    ),
  );

  Future<void> _leave() async {
    final ok = await _confirm(s.t('leave'), s.t('leave_body'), s.t('disconnect'));
    if (!ok || !mounted) return;
    _exit();
  }

  void _exit() {
    client.disconnect();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // Back closes the panel of the field's size first
        if (c.fieldSizeShown) {
          c.closeFieldSize();
        } else {
          _leave();
        }
      },
      child: Scaffold(
        backgroundColor: Palette.night,
        body: ListenableBuilder(
          // not the robot's every state: [_shape] is what of it places the parts
          listenable: Listenable.merge([c, s.settings, s.video, _shape]),
          builder: (context, _) =>
              LayoutBuilder(builder: (context, constraints) => _layout(constraints.biggest)),
        ),
      ),
    );
  }

  /// What of the robot and the controllers decides the layout: the link (the overlay over
  /// everything), the session and its camera (the views), the charging lock (the touch sticks)
  /// and the sticks that drive (the touch sticks, the notice of a missing controller).
  Object? _layoutPick() => (
    client.status == LinkStatus.connected,
    client.welcome,
    client.cameraName,
    c.dockLocked,
    c.touchSticks,
    s.sticks.any(s.settings),
  );

  /// The big view fills the screen; over it float the status bar (middle top), the bottom bar
  /// (mode left, the tools that apply now in the middle, speed right), the rail (STOP and the
  /// robot's actions), the small view, the figures and the notices, all see-through.
  Widget _layout(Size size) {
    BuildProbe.hit('drive.layout');
    if (c.gaitsOpen) _gaitsShown = true;
    if (c.actionsOpen) _actionsShown = true;
    final mapMain = c.mapMain;
    final side = (size.width * 0.27).clamp(168.0, 250.0);
    final insetHeight = side * 0.6;
    const viewTop = DriveLayout.topHeight;
    // the map's layers under the view buttons, on a robot that offers them
    final buttonsEnd = viewTop + insetHeight + 6 + ViewButtons.heightFor(side);
    final layers = c.layerToggles.isNotEmpty;
    final columnEnd = layers ? buttonsEnd + 6 + LayerToggles.heightFor(side) : buttonsEnd;
    // the control of the field's size beside the Field toggle, on a robot that offers it
    final sizeExtra = layers ? LayerToggles.extraWidth(c, side) : 0.0;
    // the panel of the field's size over the left column, the map the big view beside it
    final panel = c.fieldSizeShown;
    final panelEnd = 8 + FieldSizePanel.widthFor(side);

    // The touch sticks mirror each other, as far from the left edge as from the right one (where
    // the rail is). With room under the small view they sit in the two lower corners, beside the
    // bottom bar and clear of the picture's middle; on a short or narrow screen above the bar.
    const stick = 128.0;
    const stickEdge = DriveLayout.railWidth + 6;
    final sticksLow =
        c.touchSticks &&
        // the view buttons (and the layer toggles) end there
        size.height - 28 - stick >= columnEnd &&
        size.width - 2 * (stickEdge + stick + 8) >= 300;
    final stickBottom = sticksLow ? 28.0 : DriveLayout.bottomHeight + 34;
    // beside the column, clear of the control of the field's size and of its panel while it shows
    final stickLeft = sticksLow
        ? stickEdge
        : math.max(side + 18 + sizeExtra, panel ? panelEnd + 10 : 0.0);
    final besideSticks = sticksLow ? stickEdge + stick + 8 : 8.0;

    // the two views show the robot's every state: each listens to it itself
    final cameraView = ListenableBuilder(
      listenable: client,
      builder: (context, _) => _camera(mapMain),
    );
    // the panel of the field's size covers the left column: the map's robot keeps clear of it
    final mapLeft = panel ? panelEnd + 16 : side + 16;
    final map = ListenableBuilder(
      listenable: client,
      builder: (context, _) => _map(mapMain, mapLeft),
    );

    return Stack(
      children: [
        // the big view, the whole screen; both views keep their key when they swap, so the video
        // keeps playing
        Positioned.fill(
          key: ValueKey(mapMain ? 'map' : 'camera'),
          child: ViewBox(child: mapMain ? map : cameraView),
        ),

        // the small view, its buttons and the telemetry, down the left of the view
        Positioned(
          key: ValueKey(mapMain ? 'camera' : 'map'),
          left: 8,
          top: viewTop,
          width: side,
          height: insetHeight,
          child: ViewBox(onTap: c.swapViews, child: mapMain ? cameraView : map),
        ),
        Positioned(
          key: const ValueKey('view-buttons'),
          left: 8,
          top: viewTop + insetHeight + 6,
          width: side,
          // the map listens to the viewport itself: a pinch does not rebuild the whole screen
          child: ListenableBuilder(
            listenable: _viewButtons,
            builder: (context, _) => ViewButtons(c: c),
          ),
        ),
        if (layers)
          Positioned(
            key: const ValueKey('layer-toggles'),
            left: 8,
            top: buttonsEnd + 6,
            // the note may run past the small view, clear of the touch sticks
            width: c.touchSticks
                ? side + sizeExtra
                : (size.width / 2 - 8).clamp(side + sizeExtra, size.width),
            child: ListenableBuilder(
              listenable: _layers,
              builder: (context, _) => LayerToggles(c: c, width: side),
            ),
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
              : (c.touchSticks ? size.width - side - 8 : size.width / 2),
          bottom: DriveLayout.bottomHeight + 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ListenableBuilder(
              listenable: client,
              builder: (context, _) => InfoStrip(c: c, mapMain: mapMain, onOpenPatrol: _openPatrol),
            ),
          ),
        ),
        Positioned(
          key: const ValueKey('zoom'),
          right: sticksLow ? besideSticks + 8 : DriveLayout.railWidth + 10,
          bottom: DriveLayout.bottomHeight + 2,
          child: ListenableBuilder(
            listenable: client,
            builder: (context, _) => ZoomFigures(c: c, mapMain: mapMain),
          ),
        ),

        if (c.ptzShown) ...[
          // drag the picture to pan and tilt, pinch to zoom
          Positioned.fill(
            key: const ValueKey('ptz-touch'),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onScaleStart: c.ptz.touchStart,
              onScaleUpdate: c.ptz.touchUpdate,
              onScaleEnd: c.ptz.touchEnd,
            ),
          ),
          if (s.settings.controller != Controller.retroid)
            Positioned(
              key: const ValueKey('ptz-joy'),
              right: DriveLayout.railWidth + 4,
              bottom: c.touchSticks ? stickBottom + stick + 8 : DriveLayout.bottomHeight + 36,
              child: PtzJoyChip(on: c.ptz.joy, onTap: c.togglePtzJoy),
            ),
        ],

        if (c.touchSticks) ...[
          Positioned(
            key: const ValueKey('stick-left'),
            left: stickLeft,
            bottom: stickBottom,
            child: TouchStick(
              size: stick,
              enabled: !c.dockLocked,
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
              enabled: !c.dockLocked,
              onChanged: (value) => s.sticks.touch(right: value),
            ),
          ),
        ],

        // the camera choice and the notices, over the middle of the view; after the sticks, whose
        // touch square would otherwise take the touches of "hold to release" on a short screen
        Positioned(
          key: const ValueKey('notices'),
          left: panel ? panelEnd + 10 : side + 18,
          right: DriveLayout.railWidth + 4,
          top: viewTop,
          child: ListenableBuilder(
            listenable: _notices,
            builder: (context, _) => Notices(c: c, mapMain: mapMain),
          ),
        ),

        // the robot's gaits behind "Gait", sliding out of the rail like the actions
        AnimatedPositioned(
          key: const ValueKey('gaits'),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: viewTop,
          bottom: DriveLayout.bottomHeight,
          right: c.gaitsOpen ? DriveLayout.railWidth : -320,
          width: 300,
          // slid shut: no longer built
          onEnd: () {
            if (!c.gaitsOpen && _gaitsShown) setState(() => _gaitsShown = false);
          },
          child: IgnorePointer(
            ignoring: !c.gaitsOpen,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: c.gaitsOpen ? 1 : 0,
              child: _gaitsShown
                  ? ListenableBuilder(
                      listenable: client,
                      builder: (context, _) => GaitMenu(c: c),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),

        // the robot's actions behind "More", sliding out of the rail
        AnimatedPositioned(
          key: const ValueKey('actions'),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: viewTop,
          bottom: DriveLayout.bottomHeight,
          right: c.actionsOpen ? DriveLayout.railWidth : -320,
          width: 300,
          // slid shut: no longer built
          onEnd: () {
            if (!c.actionsOpen && _actionsShown) setState(() => _actionsShown = false);
          },
          child: IgnorePointer(
            ignoring: !c.actionsOpen,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: c.actionsOpen ? 1 : 0,
              child: _actionsShown
                  ? ListenableBuilder(
                      listenable: client,
                      builder: (context, _) => ActionDrawer(c: c),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),

        // the field's size beside the map: over the left column, above the touch sticks where they
        // stand in the corners
        if (panel)
          Positioned(
            key: const ValueKey('field-size'),
            left: 8,
            top: viewTop,
            width: panelEnd - 8,
            bottom: sticksLow ? stickBottom + stick + 8 : DriveLayout.bottomHeight,
            child: ListenableBuilder(
              listenable: c.fieldSize,
              builder: (context, _) => FieldSizePanel(c: c),
            ),
          ),

        // a finger's height; its plate leaves the edge of the views below free
        Positioned(
          key: const ValueKey('top'),
          left: 8,
          right: 8,
          top: 2,
          height: Hit.min,
          child: ListenableBuilder(
            listenable: _top,
            builder: (context, _) => StatusBar(c: c),
          ),
        ),
        Positioned(
          key: const ValueKey('rail'),
          top: viewTop,
          bottom: DriveLayout.bottomHeight,
          right: 8,
          width: 64,
          // STOP is here: built on every change of the screen or the robot, as always
          child: ListenableBuilder(
            listenable: _rail,
            builder: (context, _) => ActionRail(c: c),
          ),
        ),
        Positioned(
          key: const ValueKey('bottom'),
          left: besideSticks,
          right: besideSticks,
          bottom: 6,
          height: BottomBar.height,
          child: ListenableBuilder(
            listenable: _bottom,
            builder: (context, _) => BottomBar(
              c: c,
              onOpenRoutes: _openRoutes,
              onOpenPatrol: _openPatrol,
              onOpenSettings: _openSettings,
            ),
          ),
        ),

        if (client.status != LinkStatus.connected)
          Positioned.fill(
            key: const ValueKey('overlay'),
            child: ListenableBuilder(
              listenable: client,
              builder: (context, _) => LinkOverlay(c: c, onExit: _exit),
            ),
          ),
      ],
    );
  }

  /// The camera picture with the tags and the people the robot sees, its badges.
  Widget _camera(bool mapMain) {
    BuildProbe.hit('drive.camera');
    final state = client.state;
    final camera = c.offer.camera;
    return CameraView(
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
      onZoom: c.setCameraZoom,
      label: mapMain ? camera?.label(s.settings.language) : null,
      badges: mapMain ? cameraBadges(c, compact: true) : [?videoBadge(c)],
      // the big picture: over the bottom bar and the line of figures above it
      badgeInset: mapMain ? 8 : DriveLayout.bottomHeight + 28,
    );
  }

  /// The map with the robot, its route, trail and scans, the layers the robot offers (its map of
  /// the registered clouds, its field view) and NeuPAN's plan; [left]: what the left column (or
  /// the panel of the field's size) leaves free of the big map.
  Widget _map(bool mapMain, double left) {
    BuildProbe.hit('drive.map');
    final state = client.state;
    return MapView(
      viewport: c.viewport,
      points: client.lidarPoints,
      route: client.routePoints,
      trail: client.trail,
      marks: state.recording ? c.marks : const [],
      pose: state.pose,
      modeColor: Palette.forMode(state.mode),
      lidar: client.lidarEnabled,
      notLocalizedText: s.t('not_localized'),
      compact: !mapMain,
      colorMode: s.settings.lidarColor,
      afterglow: s.settings.lidarTrail,
      cloud: client.mapPoints,
      field: client.fieldView,
      // while the robot's own charging program runs its field is off: no zones
      fieldShown: !c.fieldResting,
      plan: client.planPoints,
      insets: EdgeInsets.only(
        left: left,
        top: DriveLayout.topHeight + 40,
        bottom: DriveLayout.bottomHeight + 36,
        right: DriveLayout.railWidth + 8,
      ),
    );
  }
}
