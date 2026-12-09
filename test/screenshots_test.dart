// Renders the app's screens with its real fonts at Retroid Pocket size and saves them as PNG in
// build/screenshots, for the user manual (Dharma docs/manual). Off in normal test runs:
//   flutter test --dart-define=SCREENSHOTS=true test/screenshots_test.dart
// --dart-define=LOOK=light renders the light look; --dart-define=SHOTS_DIR=<folder> saves
// the pictures there instead.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_drawer.dart';
import 'package:flutter_teleop/screens/patrol/patrol_screen.dart';
import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/screens/settings/widgets/settings_page.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');
const _look = String.fromEnvironment('LOOK', defaultValue: 'dark');
const _folder = String.fromEnvironment('SHOTS_DIR', defaultValue: 'build/screenshots');
final _frame = GlobalKey();

/// The robot commands the Genisom L1W offers on the action rail (its site.yaml).
const _l1wCommands = [
  'stand_up',
  'sit_down',
  'balance_stand_mode',
  'move_mode',
  'lock_mode',
  'slow_speed',
  'normal_speed',
  'fast_speed',
  'sdk_control_right',
  'emergency_stop',
];

/// What the Genisom L1W says when it connects.
final _l1wWelcome = <String, dynamic>{
  'name': 'genisom-l1w-01',
  'commands': stackCommands.toList(),
  'robot_commands': _l1wCommands,
  'limits': [1.0, 0.5, 1.5],
};

/// What the Lynx S10 says when it connects (s10_ros2 behind the Dharma bridge): the stack's
/// commands (robot_command and remote_avoidance among them), its driver's own, its six cameras.
final _s10Welcome = <String, dynamic>{
  'name': 'lynx-s10-01',
  'robot': 's10',
  'commands': stackCommands.toList(),
  'robot_commands': [
    'stand_up',
    'sit_down',
    'emergency_stop',
    'control_right',
    'flat_gait',
    'stairs_gait',
    'dock',
    'undock',
  ],
  'cameras': ['front', 'rear', 'left', 'right', '360', 'ptz'],
  'limits': [1.2, 0.5, 1.5],
};

/// A mall loop: 12 x 7 m with rounded corners, three inspection stops.
List<RoutePoint> _route() {
  final points = <RoutePoint>[];
  void line(double x0, double y0, double x1, double y1) {
    final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) / 0.25).round();
    for (var i = 0; i < n; i++) {
      points.add(RoutePoint(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 0));
    }
  }

  line(0, 0, 12, 0);
  line(12, 0, 12, 7);
  line(12, 7, 0, 7);
  line(0, 7, 0, 0);
  points.add(const RoutePoint(0, 0, 0));
  const stops = [Offset(6, 0), Offset(12, 3.5), Offset(6, 7)];
  return [
    for (final p in points)
      stops.any((s) => (s - Offset(p.x, p.y)).distance < 0.13) ? RoutePoint(p.x, p.y, 10) : p,
  ];
}

/// Shop fronts and the outer walls as the lidar sees them from the robot at (x, y, yaw).
Float32List _lidar(double x, double y, double yaw) {
  final walls = <Offset>[];
  void wall(double x0, double y0, double x1, double y1) {
    final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) / 0.12).round();
    for (var i = 0; i <= n; i++) {
      walls.add(Offset(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n));
    }
  }

  wall(-2, -2, 14, -2);
  wall(14, -2, 14, 9);
  wall(14, 9, -2, 9);
  wall(-2, 9, -2, -2);
  wall(2, 2, 10, 2);
  wall(10, 2, 10, 5);
  wall(10, 5, 2, 5);
  wall(2, 5, 2, 2);
  final c = math.cos(-yaw), s = math.sin(-yaw);
  final out = <double>[];
  for (final w in walls) {
    final dx = w.dx - x, dy = w.dy - y;
    if (dx * dx + dy * dy > 64) continue;
    out
      ..add(c * dx - s * dy)
      ..add(s * dx + c * dy)
      ..add(0.4);
  }
  return Float32List.fromList(out);
}

Map<String, dynamic> _state({
  String mode = 'auto',
  String nav = 'FOLLOWING',
  bool estop = false,
  bool recording = false,
  String field = 'clear',
}) => {
  'mode': mode,
  'nav': nav,
  'nav_msg': 'lap 1',
  'mission': 'lap 1',
  'localization': 'apriltag "base_map" (auto start)',
  'recording': recording,
  'estop': estop,
  'field': field,
  'pose': [12.0, 2.0, math.pi / 2],
  'battery': {'pct': 78.0, 'v': 50.2, 'a': -3.1, 'temp': 34.0},
  'health': {
    'ok': true,
    'issues': [],
    'cpu': 31.0,
    'gpu': 44.0,
    'ram': 47.0,
    'ram_used': 7.2,
    'ram_total': 15.3,
    'temp': 56.0,
  },
  'inspection': {
    'on': true,
    'state': 'running',
    'model': 'qwen3-vl:2b-instruct',
    'interval': 2,
    'count': 214,
    'reports': 3,
    'queue': 3,
    'queue_max': 50,
    'last': {'cat': 'none', 'ms': 1350, 'age': 2, 'source': 'periodic'},
  },
  'people': {'on': true, 'state': 'running', 'count': 2, 'ms': 18, 'backend': 'onnxruntime-cuda'},
  'speed': {'target': 0.4, 'min': 0.1, 'max': 0.6},
  'trip': {'m': 1284.6, 's': 3412, 'v': 0.38, 'avg': 0.36, 'max': 0.61, 'since': 1794540000},
};

/// The robot's answers to the pages' own commands.
Future<CommandResult> _robot(
  String name, {
  Map<String, Object?> args = const {},
  String? label,
  bool quiet = false,
  Duration? timeout,
}) async {
  return switch (name) {
    'inspection_models' => const CommandResult(true, '', [
      {'name': 'qwen3-vl:2b-instruct', 'installed': true, 'active': true},
      {'name': 'moondream:latest', 'installed': true, 'active': false},
      {'name': 'ahmadwaqar/smolvlm2-2.2b-instruct:latest', 'installed': true, 'active': false},
    ]),
    'inspection_categories' => const CommandResult(true, '', [
      {
        'name': 'trash',
        'desc': 'any loose item lying on the floor that should not be there',
        'report': true,
        'builtin': true,
      },
      {'name': 'spill', 'desc': 'liquid, a wet patch or a puddle', 'report': true, 'builtin': true},
      {'name': 'stain', 'desc': 'a dry dirty mark or smear', 'report': false, 'builtin': true},
    ]),
    'list_sites' => const CommandResult(true, '3 sites', [
      {
        'site': 'grand_mall',
        'active': true,
        'map': true,
        'mapped': 1792396800.0,
        'routes': 3,
        'dock': true,
      },
      {'site': 'office_tower', 'active': false, 'map': true, 'mapped': 1791100000.0, 'routes': 1},
      {'site': 'plaza_timur', 'active': false, 'map': false, 'routes': 0},
    ]),
    'list_routes' => const CommandResult(true, '', [
      '/home/robot/sites/2026-10-15/093012_path.csv',
      '/home/robot/sites/2026-10-15/141508_path.csv',
      '/home/robot/sites/2026-10-16/061744_path.csv',
    ]),
    // the active site's routes are the mall loop
    'route_info' when args['site'] == null => CommandResult(true, '', {
      'points': [
        for (final p in _route()) [p.x, p.y, p.dwell],
      ],
    }),
    _ => const CommandResult(true, ''),
  };
}

Future<Services> _services(
  WidgetTester tester, {
  String mainView = 'map',
  Map<String, dynamic>? welcome,
}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'en',
    'main_view': mainView,
    'controller': 'retroid',
    'token': 'demo',
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  final client = TeleopClient()
    ..welcome = Welcome.fromJson(welcome ?? _l1wWelcome)
    ..status = LinkStatus.connected
    ..rttMs = 18;
  final route = _route();
  client.routePoints.value = route;
  client.trail.addAll([
    for (final p in route.take(route.indexWhere((p) => p.x > 11.9 && p.y > 2.0)))
      Offset(p.x + 0.03, p.y + 0.03),
  ]);
  client.lidarPoints.value = _lidar(12.0, 2.0, math.pi / 2);
  return Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput()
      ..connected = true
      ..name = 'Retroid Pocket Controller',
    video: WebRtcVideo(),
  );
}

Future<void> _show(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1334, 750); // Retroid Pocket in landscape
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _save(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() async {
    final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_folder/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Taps More on the rail, lets the drawer with every action slide out and scrolls it to its
/// gaits.
Future<void> _openActions(WidgetTester tester, {bool advanced = false}) async {
  await tester.tap(find.text('MORE'));
  // the slide starts on the next frame
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  if (advanced) {
    // the drawer's list builds what it shows: scroll down to the folded part, open it
    final advancedTitle = find.byKey(const ValueKey('drawer-advanced'));
    final list = find.descendant(of: find.byType(ActionDrawer), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(advancedTitle, 80, scrollable: list);
    await tester.tap(advancedTitle);
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('drawer-dock_start')),
      -80,
      scrollable: list,
    );
    await tester.drag(list, const Offset(0, -60));
    await tester.pump();
  }
}

Future<void> _openGaits(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('rail-gaits')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(() => Palette.use(paletteOf(_look)));
  tearDownAll(() => Palette.use(darkPalette));
  setUpAll(() async {
    if (!_enabled) return;
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  testWidgets('start screen', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    await _show(tester, ConnectScreen(services: services, autoConnect: false));
    await tester.runAsync(() async {
      final context = tester.element(find.byType(ConnectScreen));
      for (final path in ['assets/images/logo.png']) {
        await precacheImage(AssetImage(path), context);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200)); // the asset list
    });
    await tester.pump();
    await _save(tester, '01_start');
  });

  testWidgets('connection settings', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    await _show(tester, SettingsScreen(services: services, admin: true));
    final address = find.text('Port');
    // the section's list, not the column of tabs beside it
    final list = find.descendant(of: find.byType(SettingsPage), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(address, 120, scrollable: list.first);
    await tester.pump(const Duration(milliseconds: 300));
    await _save(tester, '02_connection');
  });

  testWidgets('main screen: patrol in AUTO', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    services.client.state = RobotState.fromJson(_state());
    await _show(tester, DriveScreen(services: services));
    await _save(tester, '03_main_patrol');
  });

  testWidgets('main screen: teaching a route in REMOTE', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    services.client.state = RobotState.fromJson(
      _state(mode: 'remote', nav: 'NAV_INACTIVE', recording: true),
    );
    await _show(tester, DriveScreen(services: services));
    await _save(tester, '04_main_teach');
  });

  testWidgets('main screen: e-stop engaged', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    services.client.state = RobotState.fromJson(_state(nav: 'EMERGENCY_STOP', estop: true));
    await _show(tester, DriveScreen(services: services));
    await _save(tester, '05_main_estop');
  });

  testWidgets('routes', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    await _show(tester, RoutesScreen(services: services, onRun: _robot));
    await _save(tester, '06_routes');
  });

  testWidgets('sites: using another site asks about its start point', skip: !_enabled, (
    tester,
  ) async {
    final services = await _services(tester);
    services.client.state = RobotState.fromJson({
      ..._state(mode: 'remote', nav: 'NAV_INACTIVE'),
      'localization': 'start (identity)',
      'site': 'grand_mall',
    });
    await _show(tester, RoutesScreen(services: services, onRun: _robot));
    // under the active site's routes: scrolled into view first
    final other = find.byKey(const ValueKey('site-office_tower'), skipOffstage: false);
    await tester.ensureVisible(other);
    await tester.pump();
    await tester.tap(other);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('site-use')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _save(tester, '06b_site_use');
  });

  testWidgets('sites: a route of another site', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    await _show(tester, RoutesScreen(services: services, onRun: _robot));
    final toggle = find.byKey(const ValueKey('site-toggle-office_tower'), skipOffstage: false);
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 400));
    final route = find.byKey(
      const ValueKey('route-office_tower-/home/robot/sites/2026-10-15/093012_path.csv'),
      skipOffstage: false,
    );
    await tester.ensureVisible(route);
    await tester.pump();
    await tester.tap(route);
    await tester.pump(const Duration(milliseconds: 400));
    await _save(tester, '06c_site_route');
  });

  testWidgets('sites: a route of the active site', skip: !_enabled, (tester) async {
    final services = await _services(tester, welcome: _s10Welcome);
    services.client.state = RobotState.fromJson({
      ..._state(nav: 'NAV_INACTIVE'),
      'site': 'grand_mall',
    });
    await _show(tester, RoutesScreen(services: services, onRun: _robot));
    await tester.tap(
      find.byKey(const ValueKey('route-grand_mall-/home/robot/sites/2026-10-16/061744_path.csv')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _save(tester, '06d_site_route_own');
  });

  testWidgets('inspection page and a new finding type', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    services.client.state = RobotState.fromJson(_state());
    await _show(tester, PatrolScreen(client: services.client, language: 'en', onRun: _robot));
    await _save(tester, '07_inspection');
    final add = find.byKey(const ValueKey('type-add'));
    await tester.scrollUntilVisible(add, 80, scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 300));
    await _save(tester, '08_finding_types');
    await tester.tap(add);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byKey(const ValueKey('type-name')), 'unattended_bag');
    await tester.enterText(
      find.byKey(const ValueKey('type-desc')),
      'a bag, backpack or suitcase standing alone on the floor',
    );
    await _save(tester, '09_add_type');
    // a type of its own being changed: deleting it beside the title, away from the answers
    await tester.tap(find.byKey(const ValueKey('type-cancel')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('a dry dirty mark or smear'));
    await tester.pump(const Duration(milliseconds: 400));
    await _save(tester, '09b_edit_type');
  });

  testWidgets('settings', skip: !_enabled, (tester) async {
    final services = await _services(tester);
    await _show(tester, SettingsScreen(services: services, onLeave: () {}));
    await _save(tester, '10_settings');
  });

  testWidgets('main screen: the S10 in REMOTE, every action open', skip: !_enabled, (tester) async {
    final services = await _services(tester, welcome: _s10Welcome);
    services.client.state = RobotState.fromJson(
      _state(mode: 'remote', nav: 'NAV_INACTIVE', field: 'stop'),
    );
    await _show(tester, DriveScreen(services: services));
    await _openActions(tester);
    await _save(tester, '11_s10_actions');
  });

  testWidgets('main screen: the S10 driven without obstacle avoidance', skip: !_enabled, (
    tester,
  ) async {
    final services = await _services(tester, welcome: _s10Welcome);
    services.client.state = RobotState.fromJson(
      _state(mode: 'remote', nav: 'NAV_INACTIVE', field: 'off'),
    );
    await _show(tester, DriveScreen(services: services));
    await _save(tester, '12_s10_avoidance_off');
  });

  testWidgets('main screen: the S10\'s gait menu', skip: !_enabled, (tester) async {
    final services = await _services(tester, welcome: _s10Welcome);
    services.client.state = RobotState.fromJson(
      _state(mode: 'remote', nav: 'NAV_INACTIVE', field: 'limited'),
    );
    await _show(tester, DriveScreen(services: services));
    await _openGaits(tester);
    await _save(tester, '14_s10_gaits');
  });

  testWidgets(
    'main screen: the S10\'s gait menu once its driver offers the vendor\'s regular gaits',
    skip: !_enabled,
    (tester) async {
      final services = await _services(
        tester,
        welcome: {
          ..._s10Welcome,
          'robot_commands': [
            ...(_s10Welcome['robot_commands'] as List),
            'basic_gait',
            'stairs_regular_gait',
          ],
        },
      );
      services.client.state = RobotState.fromJson(_state(mode: 'remote', nav: 'NAV_INACTIVE'));
      await _show(tester, DriveScreen(services: services));
      await _openGaits(tester);
      await _save(tester, '16_s10_regular_gaits');
    },
  );

  testWidgets(
    'main screen: the S10 on its charging program, charging and advanced open',
    skip: !_enabled,
    (tester) async {
      final services = await _services(tester, welcome: _s10Welcome);
      services.client.state = RobotState.fromJson({
        ..._state(mode: 'auto', nav: 'NAV_INACTIVE'),
        'docking': {'state': 'program', 'message': 'auto-charge running', 'charging': true},
      });
      await _show(tester, DriveScreen(services: services));
      await _openActions(tester, advanced: true);
      await _save(tester, '15_s10_docking');
    },
  );

  testWidgets('main screen: the S10 mapping a new site', skip: !_enabled, (tester) async {
    final services = await _services(tester, welcome: _s10Welcome);
    services.client.routePoints.value = const [];
    services.client.state = RobotState.fromJson({
      ..._state(mode: 'remote', nav: 'NAV_INACTIVE'),
      'site': 'plaza_timur',
      'mapping': {'site': 'plaza_timur', 'scans': 412, 'rejected': 0, 'area': 1234.5},
    });
    await _show(tester, DriveScreen(services: services));
    await _save(tester, '16_s10_mapping');
  });

  testWidgets('main screen: the L1W with every action open', skip: !_enabled, (tester) async {
    final services = await _services(tester, welcome: {..._l1wWelcome, 'robot': 'l1w'});
    services.client.state = RobotState.fromJson(_state(mode: 'remote', nav: 'NAV_INACTIVE'));
    await _show(tester, DriveScreen(services: services));
    await _openActions(tester);
    await _save(tester, '13_l1w_actions');
  });
}
