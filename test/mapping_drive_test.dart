import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/site_watch.dart';
import 'package:flutter_teleop/screens/drive/widgets/bottom_bar.dart';
import 'package:flutter_teleop/screens/drive/widgets/status_bar.dart';
import 'package:flutter_teleop/screens/drive/widgets/status_pill.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';
import 'support/state_pusher.dart';

/// A robot mapping `mall_b` in REMOTE (unless [mode] says), offering [commands]; the driver
/// answers each confirmation with [confirm] (yes when not given), one that loses something with
/// [confirmLoss] ([confirm] when not given).
Future<(SiteRobot, DriveController)> _mapping(
  WidgetTester tester, {
  List<String> commands = siteCommands,
  String mode = 'remote',
  Future<bool> Function(String title, String body, String action)? confirm,
  Future<bool> Function(String title, String body, String action)? confirmLoss,
}) async {
  final robot = SiteRobot()
    ..active = 'mall_b'
    ..mapping = 'mall_b';
  robot.offer(commands);
  robot.push({'mode': mode});
  final c = await controllerFor(tester, robot, confirm: confirm, confirmLoss: confirmLoss);
  return (robot, c);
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

/// The bottom bar alone, as wide as a Retroid Pocket.
Future<void> _bar(WidgetTester tester, DriveController c) => _show(
  tester,
  c,
  () => Center(
    child: SizedBox(
      width: 667,
      child: BottomBar(c: c, onOpenRoutes: () {}, onOpenPatrol: () {}, onOpenSettings: () {}),
    ),
  ),
);

/// The status bar alone.
Future<void> _status(WidgetTester tester, DriveController c) => _show(
  tester,
  c,
  () => Align(
    alignment: Alignment.topCenter,
    child: StatusBar(c: c),
  ),
);

Finder _tile(String label) => find.byWidgetPredicate((w) => w is Tile && w.label == label);

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('the pill: the site mapped, the figures once heard, the warnings', (tester) async {
    final (robot, c) = await _mapping(tester);
    var pill = StatusPill.of(c)!;
    expect(pill.text, 'PETA mall_b · memulai…');
    expect(pill.color, Palette.remote);
    expect(pill.icon, Icons.map_rounded);

    robot
      ..figures = {'scans': 412, 'rejected': 0, 'area': 1234.4}
      ..push();
    pill = StatusPill.of(c)!;
    expect(pill.text, 'PETA mall_b · 1234 m² · 412 scan');
    expect(pill.color, Palette.remote);

    // scans refused just now: a warning, the count said
    robot
      ..figures = {'scans': 415, 'rejected': 3, 'area': 1240.0}
      ..push();
    pill = StatusPill.of(c)!;
    expect(pill.text, 'PETA mall_b · 1240 m² · 415 scan  ·  3 scan ditolak');
    expect(pill.color, Palette.caution);
    expect(pill.icon, Icons.warning_amber_rounded);

    // not in REMOTE: the driver is told to switch
    robot
      ..figures = {'scans': 415, 'area': 1240.0}
      ..push({'mode': 'auto'});
    pill = StatusPill.of(c)!;
    expect(pill.text, 'PETA mall_b · 1240 m² · 415 scan  ·  Pindah ke REMOTE untuk memetakan');
    expect(pill.color, Palette.caution);

    // a patrol under way wins: its state is the pill
    robot.push({'nav': 'FOLLOWING'});
    expect(StatusPill.of(c)!.icon, Icons.route_rounded);

    // mapping ended: no pill
    robot
      ..mapping = null
      ..push({'nav': 'NAV_INACTIVE'});
    expect(StatusPill.of(c), isNull);
  });

  testWidgets('refused scans warn while their count rises, not for a count already there', (
    tester,
  ) async {
    // the S10's mapper refuses a scan whenever a map correction runs: a count above zero alone
    // is no warning, or the pill would stay one and hide the REMOTE hint
    final (robot, c) = await _mapping(tester);
    robot
      ..figures = {'scans': 100, 'rejected': 3, 'area': 500.0}
      ..push();
    var pill = StatusPill.of(c)!;
    expect(pill.text, 'PETA mall_b · 500 m² · 100 scan  ·  3 scan ditolak');
    expect(pill.color, Palette.remote);
    expect(pill.icon, Icons.map_rounded);
    robot
      ..figures = {'scans': 140, 'rejected': 3, 'area': 520.0}
      ..push();
    expect(StatusPill.of(c)!.color, Palette.remote);
    robot
      ..figures = {'scans': 150, 'rejected': 5, 'area': 530.0}
      ..push();
    pill = StatusPill.of(c)!;
    expect(pill.color, Palette.caution);
    expect(pill.icon, Icons.warning_amber_rounded);
    expect(c.rejectedScans.recent(DateTime.now().add(const Duration(seconds: 6))), isFalse);
  });

  testWidgets('discarding the map asks in the stop colour, on the drive screen', (tester) async {
    screenAt(tester, screenSizes['960x600']!);
    final robot = SiteRobot()
      ..active = 'mall_b'
      ..mapping = 'mall_b';
    addTearDown(robot.dispose);
    connect(robot, s10Welcome());
    robot.push({'mode': 'remote'});
    // a pad in hand: no touch sticks beside the bar, every tool of it shown
    final services = await servicesFor(tester, robot, prefs: {'controller': 'retroid'});
    await showScreen(tester, DriveScreen(services: services));
    await tester.tap(find.byKey(const ValueKey('mapping-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Buang peta yang belum disimpan?'), findsOneWidget);
    final go = tester.widget<FilledButton>(find.byKey(const ValueKey('drive-confirm')));
    expect(go.style!.backgroundColor!.resolve(const <WidgetState>{}), Palette.stopStrong);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Buang')), findsOne);
    await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
    await tester.pumpAndSettle();
    expect(robot.names, isNot(contains('mapping_stop')));
    await tester.tap(find.byKey(const ValueKey('mapping-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drive-confirm')));
    await tester.pumpAndSettle();
    expect(robot.last('mapping_stop'), {'save': false});
  });

  testWidgets('the bar while mapping: Save, Finish and Discard, each said with the site', (
    tester,
  ) async {
    var answer = false;
    final asked = <String>[];
    final lost = <(String, String)>[];
    final (robot, c) = await _mapping(
      tester,
      confirm: (title, body, action) async {
        asked.add(title);
        return true;
      },
      confirmLoss: (title, body, action) async {
        lost.add((title, action));
        return answer;
      },
    );
    await _bar(tester, c);
    expect(find.byKey(const ValueKey('mapping-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('mapping-finish')), findsOneWidget);
    expect(find.byKey(const ValueKey('mapping-cancel')), findsOneWidget);
    expect(_tile('Simpan'), findsOneWidget);
    expect(_tile('Selesai'), findsOneWidget);
    // not Batal: that is the dialog's answer that keeps mapping
    expect(_tile('Buang'), findsOneWidget);
    expect(_tile('Batal'), findsNothing);
    // mapping is all the bar offers now
    for (final idle in ['Rekam', 'Situs', 'Mulai']) {
      expect(_tile(idle), findsNothing, reason: idle);
    }

    await tester.tap(_tile('Simpan'));
    await tester.pump();
    expect(robot.last('mapping_save'), isEmpty);
    expect(c.toast?.text, 'Peta mall_b disimpan');

    // discarding asks first, as a loss; no means nothing goes out
    await tester.tap(_tile('Buang'));
    await tester.pump();
    expect(lost, [('Buang peta yang belum disimpan?', 'Buang')]);
    expect(asked, isEmpty);
    expect(robot.names, isNot(contains('mapping_stop')));
    answer = true;
    await tester.tap(_tile('Buang'));
    await tester.pump();
    expect(robot.last('mapping_stop'), {'save': false});
    expect(c.toast?.text, 'Pemetaan dihentikan; mall_b tetap aktif');

    // the robot maps again; Finish saves and stops
    robot
      ..mapping = 'mall_b'
      ..push();
    await tester.pump();
    await tester.tap(_tile('Selesai'));
    await tester.pump();
    expect(robot.last('mapping_stop'), {'save': true});
    expect(c.toast?.text, 'Peta mall_b disimpan, pemetaan selesai');
    // the robot stopped mapping: the usual tools again, the routes page called Sites
    expect(_tile('Selesai'), findsNothing);
    expect(_tile('Situs'), findsOneWidget);
    expect(_tile('Rute'), findsNothing);
  });

  testWidgets('a refusal of a mapping tool shows in Indonesian; the others wait for one', (
    tester,
  ) async {
    final (robot, c) = await _mapping(tester);
    robot.answers['mapping_save'] = SiteRobot.refused('mapping/save did not answer');
    final held = robot.hold('mapping_stop');
    await _bar(tester, c);
    await tester.tap(_tile('Selesai'));
    await tester.pump();
    // finishing: Save and Discard wait for it
    expect(tester.widget<Tile>(_tile('Simpan')).onPressed, isNull);
    expect(tester.widget<Tile>(_tile('Buang')).onPressed, isNull);
    expect(tester.widget<Tile>(_tile('Selesai')).busy, isTrue);
    held.complete(SiteRobot.refused('mapping/stop is not available'));
    await tester.pump();
    expect(c.toast?.text, 'Selesai: mapping/stop tidak tersedia di robot');
    await tester.tap(_tile('Simpan'));
    await tester.pump();
    expect(c.toast?.text, 'Simpan: mapping/save tidak menjawab');
  });

  testWidgets('without mapping_stop no mapping tools; without list_sites the page is Rute', (
    tester,
  ) async {
    final (_, c) = await _mapping(
      tester,
      commands: ['list_routes', 'load_route', 'record_start', 'nav_start'],
    );
    await _bar(tester, c);
    expect(_tile('Selesai'), findsNothing);
    expect(_tile('Rekam'), findsOneWidget);
    expect(_tile('Rute'), findsOneWidget);
    expect(_tile('Situs'), findsNothing);
  });

  testWidgets('a patrol under way keeps its own tools while a site is mapped', (tester) async {
    final (robot, c) = await _mapping(tester);
    robot.push({'nav': 'FOLLOWING', 'mode': 'auto'});
    await _bar(tester, c);
    expect(_tile('Akhiri'), findsOneWidget);
    expect(_tile('Selesai'), findsNothing);
  });

  testWidgets('the SITUS cell: the active site, none, or nothing from an older robot', (
    tester,
  ) async {
    final (robot, c) = await _mapping(tester);
    await _status(tester, c);
    expect(find.text('SITUS'), findsOneWidget);
    expect(find.text('mall_b'), findsOneWidget);
    await tester.tap(find.text('mall_b'));
    await tester.pump();
    expect(c.toast?.text, 'Situs aktif: mall_b');

    robot
      ..active = 'a_very_long_site_name_for_the_bar'
      ..mapping = null
      ..push();
    await tester.pump();
    expect(find.text('a_very_long_sit…'), findsOneWidget);
    await tester.tap(find.text('a_very_long_sit…'));
    await tester.pump();
    expect(c.toast?.text, 'Situs aktif: a_very_long_site_name_for_the_bar');

    robot
      ..active = ''
      ..push();
    await tester.pump();
    expect(find.text('Tidak ada'), findsOneWidget);
  });

  testWidgets('an older robot sends no site: no SITUS cell', (tester) async {
    final client = PushClient();
    final c = await controllerFor(tester, client);
    client.pushState(RobotState.fromJson({'seq': 1, 'mode': 'remote'}));
    await _status(tester, c);
    expect(find.text('SITUS'), findsNothing);
  });

  testWidgets('the route guard\'s refusal of a patrol start shows in Indonesian', (tester) async {
    final (robot, c) = await _mapping(tester, mode: 'auto');
    robot
      ..mapping = null
      ..push();
    robot.answers['nav_start'] = SiteRobot.refused(
      'the loaded route is not of mall_b: load one of its routes first',
    );
    await c.navPrimary();
    expect(
      c.toast?.text,
      'Patroli dimulai: Rute yang dimuat bukan milik mall_b: muat salah satu rutenya dulu',
    );
  });

  test('a new active site forgets the trail, the scans and the route; the first one does not', () {
    final client = PushClient();
    addTearDown(client.dispose);
    final watch = SiteWatch(client);
    addTearDown(watch.dispose);
    void draw() {
      client.trail.add(const Offset(1, 2));
      client.lidarPoints.value = Float32List.fromList([1, 2, 0.4]);
      client.routePoints.value = const [RoutePoint(0, 0, 0), RoutePoint(1, 0, 0)];
    }

    void site(String? name, int seq) =>
        client.pushState(RobotState.fromJson({'seq': seq, 'site': ?name}));

    draw();
    site('mall_a', 1); // the first site of the session
    expect(client.trail, isNotEmpty);
    expect(client.routePoints.value, isNotEmpty);
    site('mall_a', 2);
    expect(client.trail, isNotEmpty);

    site('mall_b', 3);
    expect(client.trail, isEmpty);
    expect(client.lidarPoints.value, isNull);
    expect(client.routePoints.value, isEmpty);

    // no site is active, then one is: the map frame changed both times
    draw();
    site('', 4);
    expect(client.trail, isEmpty);
    draw();
    site('mall_b', 5);
    expect(client.routePoints.value, isEmpty);

    // a state without a site (an older bridge) forgets nothing
    draw();
    site(null, 6);
    site('mall_c', 7);
    expect(client.trail, isNotEmpty);
  });
}
