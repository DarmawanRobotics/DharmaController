/// A patrol from the dock on the handhelds' screens, the Skydroid G12 (753 x 423 dp) and the
/// Retroid Pocket (667 x 375 dp), in both languages: the toggle before Start, the banner while it
/// runs and the notice of its end take their room and nothing overflows.
library;

import 'dart:io';

import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// The two handhelds in physical pixels, two to a dp, and the controller of each.
const _screens = {
  '753x423 (g12)': (size: Size(1506, 846), controller: 'g12'),
  '667x375 (retroid)': (size: Size(1334, 750), controller: 'retroid'),
};

/// What the robot says on every screen here (the welcome is an S10's, the stack's commands with
/// dock_patrol among them), besides what a case adds.
const _base = <String, Object?>{
  'mode': 'auto',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'localization': 'apriltag "base_map" (auto start)',
  'pose': [12.0, 2.0, 1.57],
  'battery': {'pct': 78.0, 'v': 50.2, 'a': -3.1, 'temp': 34.0},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'gpu': 44.0, 'ram': 47.0, 'temp': 56.0},
  'net': {'online': true, 'ms': 42.0},
  'speed': {'target': 0.4, 'min': 0.1, 'max': 0.6},
};

/// A route with a long name, as an operator names one.
const _route = '20261015_093012_lobby_to_loading_bay_east.csv';

Map<String, Object?> _patrol(String phase, {String message = '', String docking = 'idle'}) => {
  'docking': {'state': docking},
  'dock_patrol': {'phase': phase, 'message': message, 'route': _route},
};

/// The states one after the other: the last is the one looked at (the end notice needs the
/// patrol seen running first).
final _cases = <String, List<Map<String, Object?>>>{
  'on the dock, the toggle lit': [
    {
      'docking': {'state': 'docked', 'charging': true},
    },
  ],
  'off the dock, the toggle off': [
    {
      'docking': {'state': 'idle'},
    },
  ],
  'leaving the dock': [_patrol('undocking', docking: 'undocking')],
  'patrolling, waiting for REMOTE': [
    {
      'nav': 'FOLLOWING',
      ..._patrol('patrolling', message: 'waiting to start the route: REMOTE mode'),
    },
  ],
  'returning': [_patrol('returning', message: '12.4 m to the dock', docking: 'going')],
  'failed, with the way back': [
    {'nav': 'FOLLOWING', ..._patrol('patrolling')},
    // the bridge stopped the route: the bar is back to Start, with the notice over it
    _patrol('failed', message: 'the route ended OFF_PATH: 2.1 m off the route, 3 tries'),
  ],
};

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  // the app's own letters: what overflows on the handheld overflows here
  setUpAll(loadAppFonts);

  for (final MapEntry(key: screen, value: (:size, :controller)) in _screens.entries) {
    for (final language in const ['id', 'en']) {
      // the handheld's own sticks, then a phone's touch sticks on the same screen
      for (final touch in const [false, true]) {
        final hand = touch ? 'phone' : controller;
        group('at $screen in $language with the $hand sticks, nothing overflows', () {
          for (final MapEntry(key: what, value: states) in _cases.entries) {
            testWidgets(what, (tester) async {
              screenAt(tester, size);
              final robot = SiteRobot();
              addTearDown(robot.dispose);
              connect(robot, s10Welcome());
              robot.push({..._base, ...states.first});
              final services = await servicesFor(
                tester,
                robot,
                prefs: {'controller': hand, 'language': language},
              );
              await showScreen(tester, DriveScreen(services: services));
              for (final state in states.skip(1)) {
                robot.push({..._base, ...state});
                await tester.pump();
              }
              await tester.pump(const Duration(milliseconds: 400));
              expect(tester.takeException(), isNull);

              final running = RobotState.fromJson(states.last).dockPatrolRunning;
              expect(
                find.byKey(const ValueKey('bar-from-dock')),
                running ? findsNothing : findsOneWidget,
              );
              expect(
                find.byKey(const ValueKey('bar-start')),
                running ? findsNothing : findsOneWidget,
              );
              expect(
                find.byKey(const ValueKey('bar-end')),
                running ? findsOneWidget : findsNothing,
              );
              expect(
                find.byKey(const ValueKey('dock-patrol')),
                running ? findsOneWidget : findsNothing,
              );
              final ended = states.length > 1;
              expect(
                find.byKey(const ValueKey('dock-patrol-end')),
                ended ? findsOneWidget : findsNothing,
              );
              expect(
                find.byKey(const ValueKey('dock-patrol-back')),
                ended ? findsOneWidget : findsNothing,
              );
              // the toggle and Start in sight without a scroll on the handheld's own bar
              if (!running && !touch) {
                final tools = tester.getRect(find.byKey(const ValueKey('bar-tools')));
                for (final key in const ['bar-from-dock', 'bar-start']) {
                  final rect = tester.getRect(find.byKey(ValueKey(key)));
                  expect(
                    rect.left >= tools.left - 0.5 && rect.right <= tools.right + 0.5,
                    isTrue,
                    reason: '$key at $rect, the tools at $tools',
                  );
                }
              }
            });
          }
        });
      }
    }
  }
}
