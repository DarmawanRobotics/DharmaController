import 'dart:io';

import 'package:flutter_teleop/protocol/commands.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_drawer.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

// The drive screen in each of its states at 667x375 and 960x600: nothing overflows. The other
// screens (connect, sites and routes, every settings section, patrol and its dialog) are pumped
// at both sizes in touch_targets_test, which fails on an overflow as well.

/// What the robot says on every drive screen here, besides what a case adds.
const _base = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'localization': 'apriltag "base_map" (auto start)',
  'pose': [12.0, 2.0, 1.57],
  'battery': {'pct': 78.0, 'v': 50.2, 'a': -3.1, 'temp': 34.0},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'gpu': 44.0, 'ram': 47.0, 'temp': 56.0},
  'net': {'online': true, 'ms': 42.0},
  'speed': {'target': 0.4, 'min': 0.1, 'max': 0.6},
};

/// A Genisom L1W behind the Dharma bridge.
final _l1w = <String, Object?>{
  'name': 'genisom-l1w-01',
  'robot': 'l1w',
  'commands': stackCommands.toList(),
  'robot_commands': [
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
  ],
  'limits': [1.0, 0.5, 1.5],
};

/// Opens the drawer of more actions, its advanced part too when [advanced].
Future<void> _openActions(WidgetTester tester, {bool advanced = false}) async {
  await tester.tap(find.byWidgetPredicate((w) => w is Tile && w.icon == Icons.apps_rounded));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  if (!advanced) return;
  final title = find.byKey(const ValueKey('drawer-advanced'));
  final list = find.descendant(of: find.byType(ActionDrawer), matching: find.byType(Scrollable));
  await tester.scrollUntilVisible(title, 80, scrollable: list);
  await tester.tap(title);
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _openGaits(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('rail-gaits')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// A state of the drive screen: what the robot is and says, then what the hand opens.
typedef _Case = ({
  Map<String, Object?>? welcome,
  Map<String, Object?> state,
  void Function(SiteRobot robot)? robot,
  Future<void> Function(WidgetTester tester)? open,
});

final _cases = <String, _Case>{
  'patrol in AUTO': (
    welcome: null,
    state: {'mode': 'auto', 'nav': 'FOLLOWING', 'nav_msg': 'lap 1', 'mission': 'lap 1'},
    robot: null,
    open: null,
  ),
  'teaching a route in REMOTE': (
    welcome: null,
    state: {'recording': true},
    robot: null,
    open: null,
  ),
  'e-stop engaged': (
    welcome: null,
    state: {'nav': 'EMERGENCY_STOP', 'estop': true},
    robot: null,
    open: null,
  ),
  'driven without obstacle avoidance': (
    welcome: null,
    state: {'field': 'off'},
    robot: null,
    open: null,
  ),
  'not localized, a health issue, no internet': (
    welcome: null,
    state: {
      'localization': 'lost',
      'health': {
        'ok': false,
        'issues': ['lidar: no data for 3 s', 'camera front: 2 fps'],
        'cpu': 97.0,
        'ram': 91.0,
      },
      'net': {'online': false},
    },
    robot: null,
    open: null,
  ),
  'its charging program, charging, the advanced actions open': (
    welcome: null,
    state: {
      'mode': 'auto',
      'docking': {'state': 'program', 'message': 'auto-charge running', 'charging': true},
    },
    robot: null,
    open: (tester) => _openActions(tester, advanced: true),
  ),
  'mapping a new site': (
    welcome: null,
    state: const {},
    robot: (robot) => robot
      ..active = 'mall_c'
      ..mapping = 'mall_c'
      ..figures = {'scans': 412, 'rejected': 0, 'area': 1234.5},
    open: null,
  ),
  'every action open': (welcome: null, state: const {}, robot: null, open: _openActions),
  'the gait menu open': (welcome: null, state: const {}, robot: null, open: _openGaits),
  'six cameras': (
    welcome: s10Welcome(cameras: ['front', 'rear', 'left', 'right', '360', 'ptz']),
    state: const {},
    robot: null,
    open: null,
  ),
  'an L1W, every action open': (welcome: _l1w, state: const {}, robot: null, open: _openActions),
};

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  // the app's own letters: what overflows on the handheld overflows here
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    // the handheld of that size: a Retroid Pocket, a Skydroid G12
    final controller = size.width / 2 < 700 ? 'retroid' : 'g12';
    group('at $name ($controller), nothing overflows on the drive screen', () {
      for (final MapEntry(key: what, value: c) in _cases.entries) {
        testWidgets(what, (tester) async {
          screenAt(tester, size);
          final robot = SiteRobot();
          addTearDown(robot.dispose);
          connect(robot, c.welcome ?? s10Welcome());
          c.robot?.call(robot);
          robot.push({..._base, ...c.state});
          final services = await servicesFor(tester, robot, prefs: {'controller': controller});
          await showScreen(tester, DriveScreen(services: services));
          await c.open?.call(tester);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
