/// The sites page: a route names its site and waits for a site change, a load that left the
/// robot unlocalized says why, and a picked route whose list is not coming gives way to its site.
library;

import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// Opens the sites page at [size] over a stand-in drive screen, the robot offering every site
/// command and localized at its start point.
Future<SiteRobot> _open(WidgetTester tester, Size size) async {
  screenAt(tester, size);
  final robot = SiteRobot()..offer(siteCommands);
  robot.push();
  addTearDown(robot.dispose);
  final services = await servicesFor(tester, robot);
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      theme: buildTheme(),
      home: const Scaffold(body: Center(child: Text('drive'))),
    ),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => RoutesScreen(services: services, onRun: robot.run),
    ),
  );
  await tester.pumpAndSettle();
  return robot;
}

/// The widget under [key], also when it is scrolled out of the narrow list (but built).
Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// The button under [key]: null when it is off.
VoidCallback? _pressed(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(_key(key)).onPressed;

/// Scrolls [key] into view and taps it; [settle] false while a held command spins.
Future<void> _tap(WidgetTester tester, String key, {bool settle = true}) async {
  await tester.ensureVisible(_key(key));
  await (settle ? tester.pumpAndSettle() : tester.pump());
  await tester.tap(find.byKey(ValueKey(key)));
  await (settle ? tester.pumpAndSettle() : tester.pump(const Duration(milliseconds: 300)));
}

/// Lets the page's last message go.
Future<void> _quiet(WidgetTester tester) => tester.pump(const Duration(seconds: 7));

const _routeTools = ['route-load', 'route-rename', 'route-delete'];

void main() {
  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    group(name, () {
      testWidgets('a route names its site; while a site is used its tools wait', (tester) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'route-mall_a-lobby_loop.csv');
        for (final tool in _routeTools) {
          expect(_pressed(tester, tool), isNotNull, reason: tool);
        }

        // mall_b is being used (up to a minute): the robot's routes directory may be mall_b's
        // any moment, so mall_a's route waits, whatever the operator picks meanwhile
        final held = robot.hold('load_site');
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-use');
        await _tap(tester, 'origin-no', settle: false);
        await _tap(tester, 'route-mall_a-lobby_loop.csv', settle: false);
        for (final tool in _routeTools) {
          expect(_pressed(tester, tool), isNull, reason: tool);
        }
        robot.active = 'mall_b';
        robot.push();
        held.complete(SiteRobot.ok('loaded mall_b', {'site': 'mall_b', 'localized': false}));
        await tester.pumpAndSettle();

        // mall_b's own route: deleted and renamed with its site named
        await _tap(tester, 'route-mall_b-gate.csv');
        await _tap(tester, 'route-delete');
        await _tap(tester, 'route-delete-confirm');
        expect(robot.last('delete_route'), {'file': 'gate.csv', 'site': 'mall_b'});
        await _quiet(tester);
        robot.routes['mall_b']!.add('lobby.csv');
        await tester.tap(_key('routes-refresh'));
        await tester.pumpAndSettle();
        await _tap(tester, 'route-mall_b-lobby.csv');
        await _tap(tester, 'route-rename');
        await tester.enterText(find.byKey(const ValueKey('route-name')), 'gerbang');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('route-name-save')));
        await tester.pumpAndSettle();
        expect(robot.last('rename_route'), {
          'file': 'lobby.csv',
          'to': 'gerbang',
          'site': 'mall_b',
        });
        await _quiet(tester);
        await _tap(tester, 'route-load');
        expect(robot.last('load_route'), {'file': 'gerbang.csv', 'site': 'mall_b'});
        expect(find.byType(RoutesScreen), findsNothing);
      });

      testWidgets('a route of a site no longer active is refused in the robot\'s words', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'route-mall_a-lobby_loop.csv');
        // the robot's site changes in its own time (site/load publishes it before it answers)
        robot.active = 'mall_b';
        await _tap(tester, 'route-delete');
        await _tap(tester, 'route-delete-confirm');
        expect(robot.last('delete_route'), {'file': 'lobby_loop.csv', 'site': 'mall_a'});
        expect(find.text('Hapus: mall_a bukan situs aktif: pakai situs itu dulu'), findsOneWidget);
        expect(robot.routes['mall_b'], ['gate.csv']); // nothing of mall_b's was touched
        await _quiet(tester);
      });

      testWidgets('used at its start point but not localized: the robot\'s reason, and a retry', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        final held = robot.hold('load_site');
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-use');
        await _tap(tester, 'origin-yes', settle: false);
        robot.active = 'mall_b';
        robot.push();
        held.complete(
          SiteRobot.ok('loaded mall_b, not localized: localization/assume_origin did not answer', {
            'site': 'mall_b',
            'localized': false,
          }),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Situs mall_b dipakai, tetapi robot belum terlokalisasi di titik awal: '
            'localization/assume_origin tidak menjawab. Coba lagi dengan Set di titik awal.',
          ),
          findsOneWidget,
        );
        // the restart advice is for a robot not switched on there; this one was
        expect(find.textContaining('nyalakan ulang'), findsNothing);
        final notice = find.descendant(
          of: _key('site-notice'),
          matching: find.text(
            'Belum terlokalisasi di titik awal: localization/assume_origin tidak menjawab. Coba '
            'lagi dengan Set di titik awal.',
            skipOffstage: false,
          ),
          skipOffstage: false,
        );
        expect(notice, findsOneWidget);
        expect(_key('site-detail-mall_b'), findsOneWidget);

        // Set di titik awal tries again; once it worked, the line goes
        await _quiet(tester);
        await _tap(tester, 'site-origin');
        await _tap(tester, 'origin-yes');
        expect(robot.last('load_site'), {'site': 'mall_b', 'origin': true});
        expect(_key('site-notice'), findsNothing);
        await _quiet(tester);
      });

      testWidgets('a picked route whose site closed, or whose list failed, gives way to its site', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-toggle-mall_b');
        await _tap(tester, 'route-mall_b-gate.csv');
        expect(_key('route-detail-mall_b'), findsOneWidget);
        // closed, then everything listed again: its routes are not asked for any more
        await _tap(tester, 'site-toggle-mall_b');
        await tester.tap(_key('routes-refresh'));
        await tester.pumpAndSettle();
        expect(_key('site-detail-mall_b'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // open again and picked, then its list fails: the site, not a spinner
        await _tap(tester, 'site-toggle-mall_b');
        await _tap(tester, 'route-mall_b-gate.csv');
        expect(_key('route-detail-mall_b'), findsOneWidget);
        robot.answers['list_routes mall_b'] = SiteRobot.refused('control status stale');
        await tester.tap(_key('routes-refresh'));
        await tester.pumpAndSettle();
        expect(_key('site-detail-mall_b'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    });
  }
}
