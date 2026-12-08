import 'dart:io';

import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/avoidance_banner.dart';
import 'package:flutter_teleop/screens/drive/widgets/bottom_bar.dart';
import 'package:flutter_teleop/screens/drive/widgets/status_bar.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/estop_button.dart';
import 'package:flutter_teleop/widgets/priority_row.dart';
import 'package:flutter_teleop/widgets/status_banner.dart';
import 'package:flutter_teleop/widgets/status_cell.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

/// What the robot says in these tests, besides its site.
const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
  'net': {'online': true, 'ms': 42.0},
};

/// The drive screen at [size], an S10 with sites and one camera saying [state].
Future<SiteRobot> _drive(
  WidgetTester tester,
  Size size, [
  Map<String, Object?> state = _state,
]) async {
  screenAt(tester, size);
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, s10Welcome());
  robot.push(state);
  final services = await servicesFor(tester, robot, prefs: {'controller': 'retroid'});
  await showScreen(tester, DriveScreen(services: services));
  return robot;
}

/// [child] built again whenever the screen or the robot changes, as the drive screen does.
Future<void> _show(WidgetTester tester, DriveController c, Widget Function() child) =>
    tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge([c, c.client]),
            builder: (context, _) => child(),
          ),
        ),
      ),
    );

/// The bottom bar alone, as wide as a Skydroid G12, so that every tool is in view.
Future<void> _bar(WidgetTester tester, DriveController c) {
  screenAt(tester, screenSizes['960x600']!);
  return _show(
    tester,
    c,
    () => Center(
      child: BottomBar(c: c, onOpenRoutes: () {}, onOpenPatrol: () {}, onOpenSettings: () {}),
    ),
  );
}

Finder _tile(String label) => find.byWidgetPredicate((w) => w is Tile && w.label == label);

/// The labels of the status bar's cells in view.
List<String> _cells(WidgetTester tester) {
  final shown = tester.renderObject<RenderPriorityRow>(find.byType(PriorityRow)).shown;
  final cells = tester.widgetList<StatusCell>(find.byType(StatusCell)).toList();
  expect(cells.length, shown.length);
  return [
    for (final (i, cell) in cells.indexed)
      if (shown[i]) cell.label,
  ];
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('STOP stays whole on the screen, as big and in the same place, on both screens', (
    tester,
  ) async {
    final rects = <String, Rect>{};
    for (final MapEntry(key: name, value: size) in screenSizes.entries) {
      await _drive(tester, size);
      expect(tester.takeException(), isNull, reason: name);
      final screen = Offset.zero & (size / 2);
      final stop = tester.getRect(find.byType(EStopButton));
      expect(screen.intersect(stop), stop, reason: '$name: STOP is cut');
      rects[name] = stop;
      // nothing covers it: a press lands on STOP
      expect(find.byType(EStopButton).hitTestable(), findsOneWidget, reason: name);
    }
    final small = rects['667x375']!, big = rects['960x600']!;
    expect(small.size, const Size(50, 50));
    expect(big.size, small.size);
    // under the status bar, at the same height from the top and the same distance from the right
    expect(big.top, small.top);
    expect(960 - big.right, 667 - small.right);
    expect(small.top, greaterThanOrEqualTo(StatusBar.plateInset + Hit.min));
  });

  testWidgets('the status bar is a finger high and keeps its words\' size on a small screen', (
    tester,
  ) async {
    await _drive(tester, screenSizes['667x375']!);
    final bar = tester.getRect(find.byKey(const ValueKey('status-cells')));
    expect(bar.height, Hit.min);
    // a tap on a cell anywhere in that height opens its details
    for (final cell in tester.widgetList<StatusCell>(find.byType(StatusCell))) {
      if (cell.onTap == null) continue;
      expect(tester.getSize(find.byWidget(cell)).height, Hit.min, reason: cell.label);
    }
    // the words keep their size: nothing is scaled down to fit
    expect(
      find.descendant(of: find.byType(StatusBar), matching: find.byType(FittedBox)),
      findsNothing,
    );
    final value = tester.widget<Text>(
      find.descendant(of: find.byType(StatusCell).last, matching: find.byType(Text)).last,
    );
    expect(value.style?.fontSize, 14);
    expect(_cells(tester), contains('Baterai'));
  });

  testWidgets('a narrow status bar drops whole cells, the least needed first; the battery stays', (
    tester,
  ) async {
    // 2500 dp wide, room for every cell in the test's wide square letters
    screenAt(tester, const Size(5000, 1200));
    final robot = SiteRobot()..active = 'mall_a';
    robot.offer(siteCommands);
    final c = await controllerFor(tester, robot);
    robot.push({
      ..._state,
      'health': {
        'ok': false,
        'issues': ['imu'],
      },
    });
    final seen = <List<String>>[];
    for (final width in [2400.0, 1000.0, 800.0, 640.0, 480.0, 320.0, 200.0, 120.0]) {
      await _show(
        tester,
        c,
        () => Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            height: Hit.min,
            child: StatusBar(c: c),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '$width');
      final shown = _cells(tester);
      // what is shown fits
      final row = tester.getSize(find.byType(PriorityRow));
      expect(row.width, lessThanOrEqualTo(width), reason: '$width');
      seen.add(shown);
    }
    // all of them where there is room
    expect(seen.first, [
      'Sinyal · ping',
      'Lokalisasi',
      'Situs',
      'Area',
      'Kesehatan',
      'Internet',
      'Baterai',
    ]);
    // each step narrower keeps a part of what the wider one kept, in the order of need
    const order = ['Kesehatan', 'Area', 'Situs', 'Lokalisasi', 'Internet', 'Sinyal · ping'];
    for (var i = 1; i < seen.length; i++) {
      expect(seen[i].toSet().difference(seen[i - 1].toSet()), isEmpty);
      final dropped = order.where((label) => !seen[i].contains(label)).toList();
      expect(dropped, order.take(dropped.length).toList(), reason: '${seen[i]}');
    }
    expect(seen.last, ['Baterai']);
  });

  group('the bottom bar with sites', () {
    testWidgets('localized: no Lokasi or Tag in the bar, they are in the site\'s detail', (
      tester,
    ) async {
      final robot = SiteRobot();
      robot.offer(siteCommands);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'auto', 'nav': 'NAV_INACTIVE'});
      expect(c.client.state.localized, isTrue);
      await _bar(tester, c);
      expect(_tile('Situs'), findsOneWidget);
      expect(_tile('Lokasi'), findsNothing);
      expect(_tile('Tag'), findsNothing);
      expect(_tile('Rekam'), findsOneWidget);
    });

    testWidgets('not localized: Lokasi is at hand in the bar until the robot is', (tester) async {
      final robot = SiteRobot();
      robot.offer(siteCommands);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'auto', 'nav': 'NAV_INACTIVE', 'localization': 'none'});
      await _bar(tester, c);
      expect(_tile('Lokasi'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bar-localize')));
      await tester.pump();
      expect(robot.names, contains('localize'));

      robot.push({'localization': 'tag:3'});
      await tester.pump();
      expect(_tile('Lokasi'), findsNothing);
    });

    testWidgets('recording a route: Tag stays in the bar', (tester) async {
      final robot = SiteRobot();
      robot.offer([...siteCommands, 'record_stop', 'mark_stop']);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'remote', 'recording': true});
      await _bar(tester, c);
      expect(_tile('Tag'), findsOneWidget);
      expect(_tile('Selesai'), findsOneWidget);
    });

    testWidgets('a robot without sites keeps Lokasi and Tag in the bar', (tester) async {
      final robot = SiteRobot();
      robot.offer([
        for (final command in siteCommands)
          if (!command.endsWith('_site') &&
              !command.startsWith('mapping') &&
              command != 'list_sites')
            command,
      ]);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'auto', 'nav': 'NAV_INACTIVE'});
      await _bar(tester, c);
      expect(_tile('Rute'), findsOneWidget);
      expect(_tile('Lokasi'), findsOneWidget);
      expect(_tile('Tag'), findsOneWidget);
    });

    testWidgets('its tools are a glove\'s width and a finger\'s height', (tester) async {
      final robot = SiteRobot();
      robot.offer(siteCommands);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'auto', 'nav': 'NAV_INACTIVE', 'localization': 'none'});
      await _bar(tester, c);
      // the bar's plate, in the middle of what it is given
      final plate = find.descendant(of: find.byType(BottomBar), matching: find.byType(Container));
      expect(tester.getSize(plate.first).height, BottomBar.height);
      for (final tile in find.byType(Tile).evaluate()) {
        expect(tester.getSize(find.byWidget(tile.widget)), const Size(Hit.glove, Hit.min));
      }
    });
  });

  group('the banners', () {
    testWidgets('a solid banner: one line, the detail whole, a button a finger can hit', (
      tester,
    ) async {
      var pressed = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 420,
                child: StatusBanner(
                  tone: BannerTone.caution,
                  icon: Icons.battery_charging_full_rounded,
                  text: 'Program cas robot berjalan  ·  Mengisi  ·  a long message of the robot',
                  detail: 'Robot tidak bisa digerakkan. STOP membatalkan program cas.',
                  action: BannerAction('Berhenti', () => pressed++, key: const ValueKey('act')),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('banner-detail')), findsOneWidget);
      final button = tester.getSize(find.byKey(const ValueKey('act')));
      expect(button.height, greaterThanOrEqualTo(44));
      await tester.tap(find.byKey(const ValueKey('act')));
      expect(pressed, 1);
      // the colours: the banner's own, its button inside out
      final (fill, ink) = StatusBanner.colors(BannerTone.caution);
      expect((fill, ink), (Palette.caution, Palette.onCaution));
    });

    testWidgets('obstacle avoidance off: red, with Nyalakan that waits while it is asked', (
      tester,
    ) async {
      final robot = SiteRobot();
      robot.offer([...siteCommands, 'remote_avoidance']);
      final c = await controllerFor(tester, robot);
      robot.push({'mode': 'remote'});
      await _show(tester, c, () => Center(child: AvoidanceBanner(c: c)));
      final banner = tester.widget<StatusBanner>(find.byType(StatusBanner));
      expect(banner.tone, BannerTone.danger);
      expect(find.text('Nyalakan'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('avoidance-on'))).height,
        greaterThanOrEqualTo(44),
      );
      final held = robot.hold('remote_avoidance');
      await tester.tap(find.byKey(const ValueKey('avoidance-on')));
      await tester.pump();
      expect(robot.names, contains('remote_avoidance'));
      final button = tester.widget<TextButton>(find.byKey(const ValueKey('avoidance-on')));
      expect(button.onPressed, isNull);
      held.complete(SiteRobot.ok('on'));
      await tester.pump();
    });
  });
}
