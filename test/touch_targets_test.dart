import 'dart:io';

import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/screens/connect/widgets/connect_button.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_rail.dart';
import 'package:flutter_teleop/screens/drive/widgets/view_buttons.dart';
import 'package:flutter_teleop/screens/patrol/patrol_screen.dart';
import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';
import 'support/tap_targets.dart';

/// What the robot says on these screens.
const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
  'net': {'online': true, 'ms': 42.0},
};

/// Every target on the screen is 48 x 48 dp or more, apart from what [allowed] finds; and
/// nothing on it overflows.
Future<void> _meets(WidgetTester tester, {Finder? allowed}) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(TapTargets(allowed: allowed)));
}

final _railTiles = find.descendant(of: find.byType(ActionRail), matching: find.byType(Tile));
final _viewButtons = find.descendant(of: find.byType(ViewButtons), matching: find.byType(InkWell));

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  // measured with the app's own letters, as on the handheld
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    group('at $name', () {
      testWidgets('the drive screen, an S10 with sites and one camera', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        connect(robot, s10Welcome());
        robot.push(_state);
        final services = await servicesFor(tester, robot, prefs: {'controller': 'retroid'});
        await showScreen(tester, DriveScreen(services: services));

        // A Retroid is 375 dp high and its small view 180 wide: the rail's tiles share what STOP
        // leaves (all in view, no scrolling) and the four view buttons share the small view's
        // width. Each keeps a size of its own, checked here; on the G12 all are 48 and more.
        final retroid = size.width / 2 < 700;
        if (retroid) {
          final rail = tester.getRect(find.byType(ActionRail));
          for (final tile in _railTiles.evaluate()) {
            final rect = tester.getRect(find.byWidget(tile.widget));
            expect(rect.height, greaterThanOrEqualTo(30));
            expect(rect.width, Hit.glove);
            expect(rail.intersect(rect), rect, reason: 'a tile scrolled out of the rail');
          }
          for (final button in _viewButtons.evaluate()) {
            final rect = tester.getRect(find.byWidget(button.widget));
            expect(rect.height, greaterThanOrEqualTo(40));
            expect(rect.width, greaterThanOrEqualTo(40));
          }
        }
        await _meets(
          tester,
          allowed: retroid
              ? find.byWidgetPredicate(
                  (w) =>
                      _railTiles.evaluate().any((e) => e.widget == w) ||
                      _viewButtons.evaluate().any((e) => e.widget == w),
                )
              : null,
        );
        semantics.dispose();
      });

      testWidgets('the sites page: the active site, then a route of it', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        robot.offer(siteCommands);
        robot.push(_state);
        final services = await servicesFor(tester, robot);
        await showScreen(tester, RoutesScreen(services: services, onRun: robot.run));
        await tester.pumpAndSettle();
        // the active site's detail: its tools, renaming and deleting it (off)
        expect(find.byKey(const ValueKey('site-detail-mall_a')), findsOneWidget);
        await _meets(tester);

        // a route: renaming, deleting, loading
        await tester.tap(find.byKey(const ValueKey('route-mall_a-lobby_loop.csv')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('route-load')), findsOneWidget);
        await _meets(tester);

        // another site's detail: using it, renaming and deleting it
        await tester.tap(find.byKey(const ValueKey('site-mall_b')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('site-use')), findsOneWidget);
        await _meets(tester);
        semantics.dispose();
      });

      testWidgets('the connect screen', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        final services = await servicesFor(tester, robot);
        await showScreen(tester, ConnectScreen(services: services, autoConnect: false));
        // a glove high; on a Retroid the details are a little smaller as a whole, still more
        // than a finger
        final button = tester.getRect(find.byType(ConnectButton));
        expect(button.height, greaterThanOrEqualTo(size.width / 2 < 700 ? Hit.min : Hit.glove));
        await _meets(tester);
        semantics.dispose();
      });

      testWidgets('the settings, every section, opened while driving', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        connect(robot, s10Welcome());
        robot.push(_state);
        final services = await servicesFor(tester, robot, prefs: {'controller': 'g12'});
        await showScreen(tester, SettingsScreen(services: services, onLeave: () {}));
        for (final tab in ['control', 'display', 'patrol', 'system', 'about']) {
          await tester.tap(find.byKey(ValueKey('tab-$tab')));
          await tester.pumpAndSettle();
          await _meets(tester);
        }
        semantics.dispose();
      });

      testWidgets('the admin settings: the connection', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        final services = await servicesFor(tester, robot);
        await showScreen(tester, SettingsScreen(services: services, admin: true));
        await _meets(tester);
        semantics.dispose();
      });

      testWidgets('the patrol page, and a finding type being changed', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = patrolRobot();
        addTearDown(robot.dispose);
        await showScreen(tester, PatrolScreen(client: robot, language: 'id', onRun: robot.run));
        await tester.pumpAndSettle();
        await _meets(tester);

        // a type: renaming its words, reporting it, deleting it, adding one
        final stain = find.byKey(const ValueKey('type-stain'));
        await tester.scrollUntilVisible(stain, 80, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await _meets(tester);
        await tester.tap(find.descendant(of: stain, matching: find.text('a dry mark')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('type-delete')), findsOneWidget);
        await _meets(tester);
        semantics.dispose();
      });

      testWidgets('the routes page of a robot without sites', (tester) async {
        final semantics = tester.ensureSemantics();
        screenAt(tester, size);
        final robot = SiteRobot();
        addTearDown(robot.dispose);
        robot.offer([
          'list_routes',
          'route_info',
          'load_route',
          'delete_route',
          'rename_route',
          'mark_dock',
        ]);
        robot.push(_state);
        final services = await servicesFor(tester, robot);
        await showScreen(tester, RoutesScreen(services: services, onRun: robot.run));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('route-load')), findsOneWidget);
        expect(find.byKey(const ValueKey('mark-dock')), findsOneWidget);
        await _meets(tester);
        semantics.dispose();
      });
    });
  }
}
