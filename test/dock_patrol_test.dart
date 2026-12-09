/// A patrol from the dock (docs/briefs/patrol-from-dock.md): the state's `dock_patrol`, the
/// toggle before Start, the start, the banner and End while it runs, the notice of its end, and a
/// lost link in the middle of it.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_teleop/l10n/l10n.dart';
import 'package:flutter_teleop/l10n/refusal_words.dart';
import 'package:flutter_teleop/l10n/strings_en.dart';
import 'package:flutter_teleop/l10n/strings_id.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/bottom_bar.dart';
import 'package:flutter_teleop/screens/drive/widgets/notices.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart' show controllerFor;
import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

String _id(String key, [Map<String, Object> args = const {}]) => tr('id', key, args);
String _en(String key, [Map<String, Object> args = const {}]) => tr('en', key, args);

/// A Dharma bridge whose docking runs: it offers the patrol from the dock with it.
const _offer = [
  'estop',
  'estop_release',
  'set_mode',
  'nav_start',
  'nav_pause',
  'nav_resume',
  'nav_stop',
  'dock_start',
  'dock_stop',
  'dock_cancel',
  'dock_patrol',
];

const _route = '20261015_093012.csv';

/// The state's fields here: [mode], the navigation [nav], the [docking] state (charging when
/// [charging] says), and a patrol from the dock in [phase] (none without one).
Map<String, Object?> _fields({
  String mode = 'auto',
  String nav = 'NAV_INACTIVE',
  String docking = 'idle',
  bool? charging,
  String? phase,
  String message = '',
  String route = _route,
}) => {
  'mode': mode,
  'nav': nav,
  'docking': {'state': docking, 'charging': ?charging},
  'dock_patrol': phase == null ? null : {'phase': phase, 'message': message, 'route': route},
};

/// A connected robot offering [commands] and the drive controller on it; every confirmation
/// answers yes unless [confirm] says.
Future<(SiteRobot, DriveController)> _robot(
  WidgetTester tester, {
  List<String> commands = _offer,
  Future<bool> Function(String title, String body, String action)? confirm,
}) async {
  final robot = SiteRobot();
  final c = await controllerFor(tester, robot, confirm: confirm);
  robot.offer(commands);
  return (robot, c);
}

/// The notices over the bottom bar, built again whenever the controller or the robot changes.
Future<void> _show(WidgetTester tester, DriveController c) => tester.pumpWidget(
  MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([c, c.client]),
        builder: (context, _) => Column(
          children: [
            Expanded(
              child: SingleChildScrollView(child: Notices(c: c, mapMain: true)),
            ),
            BottomBar(c: c, onOpenRoutes: () {}, onOpenPatrol: () {}, onOpenSettings: () {}),
          ],
        ),
      ),
    ),
  ),
);

final _banner = find.byKey(const ValueKey('dock-patrol'));
final _end = find.byKey(const ValueKey('dock-patrol-end'));
final _back = find.byKey(const ValueKey('dock-patrol-back'));
final _toggle = find.byKey(const ValueKey('bar-from-dock'));
final _start = find.byKey(const ValueKey('bar-start'));
final _endTool = find.byKey(const ValueKey('bar-end'));

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  test(
    'state.dock_patrol: absent is none; five phases run, three end it, another does neither',
    () {
      expect(RobotState.fromJson({'seq': 1}).dockPatrol, isNull);
      expect(RobotState.fromJson({'seq': 1, 'dock_patrol': 'patrolling'}).dockPatrol, isNull);
      final state = RobotState.fromJson({
        'seq': 1,
        'dock_patrol': {'phase': 'returning', 'message': '12.4 m to the dock', 'route': _route},
      });
      final returning = state.dockPatrol!;
      expect(
        (returning.phase, returning.message, returning.route),
        ('returning', '12.4 m to the dock', _route),
      );
      expect((returning.running, returning.ended, state.dockPatrolRunning), (true, false, true));
      for (final phase in ['undocking', 'starting', 'patrolling', 'returning', 'docking']) {
        final patrol = DockPatrol.fromJson({'phase': phase})!;
        expect((patrol.running, patrol.ended), (true, false), reason: phase);
      }
      for (final phase in ['docked', 'failed', 'cancelled']) {
        final patrol = DockPatrol.fromJson({'phase': phase})!;
        expect((patrol.running, patrol.ended), (false, true), reason: phase);
        final ended = RobotState.fromJson({
          'dock_patrol': {'phase': phase},
        });
        expect(ended.dockPatrolRunning, isFalse, reason: phase);
      }
      // a phase of a later bridge, or none: not running, not ended
      for (final phase in ['paused', '', 'PATROLLING']) {
        final patrol = DockPatrol.fromJson({'phase': phase})!;
        expect((patrol.running, patrol.ended), (false, false), reason: phase);
      }
      final odd = DockPatrol.fromJson({
        'phase': 3,
        'message': null,
        'route': ['a.csv'],
      })!;
      expect((odd.phase, odd.message, odd.route, odd.running), ('', '', '', false));
      // the bridge's own command, no robot action
      expect(stackCommands, contains('dock_patrol'));
      final welcome = Welcome.fromJson({
        'commands': ['stand_up', 'dock_start', 'dock_patrol'],
      });
      expect(welcome.robotCommands, ['stand_up']);
    },
  );

  test('it holds the site changes, its refusal reads in the handheld\'s words, '
      'its words are in both languages', () {
    RobotState state(Map<String, Object?> json) => RobotState.fromJson({'seq': 1, ...json});
    // first: its route and its docking are parts of it
    for (final (phase, nav, docking) in [
      ('undocking', 'NAV_INACTIVE', 'undocking'),
      ('starting', 'TF_UNAVAILABLE', 'idle'),
      ('patrolling', 'FOLLOWING', 'idle'),
      ('returning', 'NAV_INACTIVE', 'going'),
      ('docking', 'NAV_INACTIVE', 'program'),
    ]) {
      final busy = state({
        'nav': nav,
        'recording': true,
        'docking': {'state': docking},
        'dock_patrol': {'phase': phase},
      });
      expect(siteBusyKey(busy), 'site_busy_dock_patrol', reason: phase);
    }
    // the last one, ended: the rule as before
    for (final phase in DockPatrol.endPhases) {
      expect(
        siteBusyKey(
          state({
            'dock_patrol': {'phase': phase},
          }),
        ),
        isNull,
        reason: phase,
      );
    }
    expect(
      siteBusyKey(
        state({
          'docking': {'state': 'docked'},
          'dock_patrol': {'phase': 'docked'},
        }),
      ),
      'site_busy_docking',
    );
    expect(_id('site_busy_dock_patrol'), 'Patroli dari dock sedang berjalan: akhiri dulu');
    expect(
      refusalText(_id, 'a dock patrol is running: nav_stop ends it'),
      'Patroli dari dock sedang berjalan: akhiri dulu',
    );
    expect(
      refusalText(_en, 'a dock patrol is running: nav_stop ends it'),
      'A patrol from the dock is running: end it first',
    );
    // its other refusals: as the robot said them, or in the words the app already has
    expect(
      refusalText(_id, 'no route loaded: load_route first'),
      'no route loaded: load_route first',
    );
    expect(
      refusalText(_id, 'the robot is docking: wait for it or stop docking first'),
      _id('site_busy_docking'),
    );

    // the phases in the brief's words, and English ones
    for (final (phase, id, en) in [
      ('undocking', 'Keluar dari dock', 'Leaving the dock'),
      ('starting', 'Menyiapkan patroli', 'Preparing the patrol'),
      ('patrolling', 'Patroli', 'Patrolling'),
      ('returning', 'Kembali ke dock', 'Returning to the dock'),
      ('docking', 'Docking', 'Docking'),
      ('docked', 'Selesai di dock', 'Done at the dock'),
      ('failed', 'Gagal', 'Failed'),
      ('cancelled', 'Dibatalkan', 'Cancelled'),
    ]) {
      expect((stringsId['dock_patrol_$phase'], stringsEn['dock_patrol_$phase']), (id, en));
    }
    expect(_id('dock_patrol_toggle_full'), 'Mulai & akhiri di dock');
    expect(_en('dock_patrol_toggle_full'), 'Start & end at the dock');
    expect(_id('dock_patrol_back'), 'Kembali ke dock');
    // every word of it in both tables
    bool ours(String key) => key.startsWith('dock_patrol') || key == 'site_busy_dock_patrol';
    final en = stringsEn.keys.where(ours).toSet();
    expect(en, hasLength(15));
    expect(stringsId.keys.where(ours).toSet(), en);
  });

  testWidgets('the toggle: on while docked or charging; a tap for the next start only; a new '
      'session forgets it', (tester) async {
    final (robot, c) = await _robot(tester);
    robot.push(_fields(docking: 'docked'));
    expect(c.fromDock, isTrue);
    robot.push(_fields(charging: true));
    expect(c.fromDock, isTrue);
    robot.push(_fields(docking: 'program', charging: false));
    expect(c.fromDock, isFalse);
    robot.push(_fields());
    expect(c.fromDock, isFalse);

    // a tap sets it, whatever the robot's state does until a start
    c.toggleFromDock();
    expect(c.fromDock, isTrue);
    robot.push(_fields(docking: 'docked'));
    c.toggleFromDock();
    robot.push(_fields());
    expect(c.fromDock, isFalse);
    robot.push(_fields(docking: 'docked'));
    expect(c.fromDock, isFalse, reason: 'set off, on the dock too');

    // a refused start keeps it: the patrol it was set for has not started
    robot.push(_fields());
    c.toggleFromDock();
    robot.answers['dock_patrol'] = SiteRobot.refused('no route loaded: load_route first');
    await c.navPrimary();
    expect(robot.names, ['dock_patrol']);
    expect(c.toast?.text, 'Patroli dari dock dimulai: no route loaded: load_route first');
    expect(c.fromDock, isTrue);

    // a start that went: as the state says again
    robot.answers.remove('dock_patrol');
    await c.navPrimary();
    expect(robot.names, ['dock_patrol', 'dock_patrol']);
    expect(c.fromDock, isFalse);

    // a patrol seen running spends it too (its answer lost with the link)
    c.toggleFromDock();
    robot.push(_fields(nav: 'FOLLOWING'));
    robot.push(_fields());
    expect(c.fromDock, isFalse);
    c.toggleFromDock();
    robot.push(_fields(phase: 'starting'));
    robot.push(_fields(phase: 'cancelled'));
    expect(c.fromDock, isFalse);

    // a new session: as the state says, also on the same robot; a lost link keeps it
    c.toggleFromDock();
    robot.status = LinkStatus.lost;
    robot.push(_fields());
    robot.status = LinkStatus.connected;
    robot.push(_fields());
    expect(c.fromDock, isTrue);
    robot.disconnect();
    robot.offer(_offer);
    robot.push(_fields());
    expect(c.fromDock, isFalse);
  });

  testWidgets('Start: AUTO first from REMOTE, then dock_patrol with the toggle on, nav_start with '
      'it off; the charging lock holds both', (tester) async {
    final (robot, c) = await _robot(tester);
    robot.push(_fields(mode: 'remote', docking: 'docked'));
    await c.navPrimary();
    expect(robot.names, ['set_mode', 'dock_patrol']);
    expect(robot.asked.first.$2, {'mode': 'auto'});
    expect(robot.asked.last.$2, isEmpty);
    expect(c.toast?.text, 'Patroli dari dock dimulai');

    // not on the dock: the route alone, as before
    robot.asked.clear();
    robot.push(_fields(mode: 'remote'));
    await c.navPrimary();
    expect(robot.names, ['set_mode', 'nav_start']);

    // in AUTO, set on: dock_patrol alone, and none of its steps
    robot.asked.clear();
    robot.push(_fields());
    c.toggleFromDock();
    await c.navPrimary();
    expect(robot.names, ['dock_patrol']);

    // set off on the dock: nav_start
    robot.asked.clear();
    robot.push(_fields(docking: 'docked'));
    c.toggleFromDock();
    await c.navPrimary();
    expect(robot.names, ['nav_start']);

    // the robot's own charging program has it: nothing starts, as before
    robot.asked.clear();
    robot.push(_fields(mode: 'remote', docking: 'program', charging: true));
    expect(c.fromDock, isTrue);
    await c.navPrimary();
    expect(robot.asked, isEmpty);
    expect(c.toast?.text, startsWith('Robot di program cas'));

    // a refusal in the handheld's words, like every command's
    robot.push(_fields(docking: 'docked'));
    robot.answers['dock_patrol'] = SiteRobot.refused('a dock patrol is running: nav_stop ends it');
    await c.navPrimary();
    expect(
      c.toast?.text,
      'Patroli dari dock dimulai: Patroli dari dock sedang berjalan: akhiri dulu',
    );
    expect(robot.names, ['dock_patrol']);
  });

  testWidgets('an answer lost with the link is no failure while the state shows it running', (
    tester,
  ) async {
    final (robot, c) = await _robot(tester);
    robot.push(_fields(docking: 'docked'));
    var held = robot.hold('dock_patrol');
    unawaited(c.navPrimary());
    await tester.pump();
    expect(c.busy, contains('dock_patrol'));
    robot.push(_fields(docking: 'undocking', phase: 'undocking'));
    held.complete(const CommandResult(false, 'connection reset'));
    await tester.pump();
    expect(c.busy, isEmpty);
    expect(c.toast, isNull);

    // lost before anything ran: it says so
    robot.push(_fields(docking: 'docked', phase: 'cancelled'));
    held = robot.hold('dock_patrol');
    unawaited(c.navPrimary());
    await tester.pump();
    held.complete(const CommandResult(false, 'timeout'));
    await tester.pump();
    expect(c.toast?.text, 'Patroli dari dock dimulai: timeout');
  });

  testWidgets('without dock_patrol offered: no toggle, banner or notice, and Start is nav_start', (
    tester,
  ) async {
    final (robot, c) = await _robot(
      tester,
      commands: [
        for (final command in _offer)
          if (command != 'dock_patrol') command,
      ],
    );
    await _show(tester, c);
    robot.push(_fields(mode: 'remote', docking: 'docked', charging: true));
    await tester.pump();
    expect(_toggle, findsNothing);
    expect(c.fromDock, isFalse);
    c.toggleFromDock();
    expect(c.fromDock, isFalse);
    await c.navPrimary();
    expect(robot.names, ['set_mode', 'nav_start']);

    // a state with one changes nothing here
    robot.push(_fields(phase: 'returning', message: '3 m'));
    await tester.pump();
    expect(c.dockPatrol, isNull);
    expect(_banner, findsNothing);
    expect(_start, findsOneWidget);
    robot.push(_fields(phase: 'failed', message: 'e-stop engaged'));
    await tester.pump();
    expect(c.dockPatrolEnd, isNull);
    expect(_end, findsNothing);
  });

  testWidgets('while it runs: End (nav_stop) in every phase, Pause only on its route, no Start '
      'and no toggle', (tester) async {
    final (robot, c) = await _robot(tester);
    await _show(tester, c);
    final pause = find.byWidgetPredicate(
      (w) => w is Tile && (w.label == 'Jeda' || w.label == 'Lanjut'),
    );
    for (final (phase, nav, docking) in [
      ('undocking', 'NAV_INACTIVE', 'undocking'),
      ('starting', 'TF_UNAVAILABLE', 'idle'),
      ('patrolling', 'FOLLOWING', 'idle'),
      // docking drives on the follower: still no pause
      ('returning', 'FOLLOWING', 'going'),
      ('docking', 'GOAL_REACHED', 'program'),
    ]) {
      robot.asked.clear();
      robot.push(_fields(nav: nav, docking: docking, phase: phase));
      await tester.pump();
      expect(_start, findsNothing, reason: phase);
      expect(_toggle, findsNothing, reason: phase);
      expect(pause, phase == 'patrolling' ? findsOneWidget : findsNothing, reason: phase);
      // the robot's own program running or not
      expect(tester.widget<Tile>(_endTool).label, 'Akhiri', reason: phase);
      await tester.tap(_endTool);
      await tester.pump();
      expect(robot.names, ['nav_stop'], reason: phase);
      expect(robot.asked.single.$2, isEmpty, reason: phase);
      // nothing starts from the controller either
      if (phase != 'patrolling') {
        await c.navPrimary();
        expect(robot.names, ['nav_stop'], reason: phase);
      }
    }

    // on its route: pause and resume as a patrol's; a route that ended starts nothing
    robot.asked.clear();
    robot.push(_fields(nav: 'FOLLOWING', phase: 'patrolling'));
    await c.navPrimary();
    robot.push(_fields(mode: 'remote', nav: 'PAUSED', phase: 'patrolling'));
    await tester.pump();
    expect(tester.widget<Tile>(pause).label, 'Lanjut');
    await c.navPrimary();
    robot.push(_fields(nav: 'GOAL_REACHED', phase: 'patrolling'));
    await c.navPrimary();
    expect(robot.names, ['nav_pause', 'set_mode', 'nav_resume']);
    expect(c.toast?.text, 'Patroli dari dock sedang berjalan: akhiri dulu');
  });

  testWidgets('the banner: the phase in the brief\'s words, what it waits for, the route', (
    tester,
  ) async {
    final (robot, c) = await _robot(tester);
    await _show(tester, c);
    for (final (phase, label) in [
      ('undocking', 'Keluar dari dock'),
      ('starting', 'Menyiapkan patroli'),
      ('patrolling', 'Patroli'),
      ('returning', 'Kembali ke dock'),
      ('docking', 'Docking'),
    ]) {
      robot.push(_fields(phase: phase, message: 'waiting to start the route: REMOTE mode'));
      await tester.pump();
      expect(find.byKey(ValueKey('dock-patrol-$phase')), findsOneWidget, reason: phase);
      expect(
        find.text('$label  ·  waiting to start the route: REMOTE mode'),
        findsOneWidget,
        reason: phase,
      );
      expect(find.text('Patroli dari dock  ·  $_route'), findsOneWidget, reason: phase);
    }
    // nothing to wait for: the phase alone; no route named: the patrol alone
    robot.push(_fields(phase: 'patrolling', route: ''));
    await tester.pump();
    expect(find.text('Patroli'), findsOneWidget);
    expect(find.text('Patroli dari dock'), findsOneWidget);

    await tester.runAsync(() => c.s.settings.update(language: 'en'));
    robot.push(_fields(phase: 'returning', message: '12.4 m', route: 'lobby_loop.csv'));
    await tester.pump();
    expect(find.text('Returning to the dock  ·  12.4 m'), findsOneWidget);
    expect(find.text('Patrol from the dock  ·  lobby_loop.csv'), findsOneWidget);

    // ended: no banner
    robot.push(_fields(phase: 'docked', docking: 'docked'));
    await tester.pump();
    expect(_banner, findsNothing);
  });

  testWidgets('its end: once, for 10 s, a failure with why; then "Kembali ke dock" sends '
      'dock_start, asked first', (tester) async {
    final asked = <String>[];
    final (robot, c) = await _robot(
      tester,
      confirm: (title, body, action) async {
        asked.add(title);
        return true;
      },
    );
    await _show(tester, c);
    // a session that finds the last one ended: no news
    robot.push(_fields(docking: 'docked', phase: 'docked'));
    await tester.pump();
    expect(c.dockPatrolEnd, isNull);
    expect(_end, findsNothing);

    // one runs and fails: told at once, with why and the way back
    robot.push(_fields(nav: 'FOLLOWING', phase: 'patrolling'));
    await tester.pump();
    const why = 'the route ended OFF_PATH: 2.1 m off the route';
    robot.push(_fields(nav: 'OFF_PATH', phase: 'failed', message: why));
    await tester.pump();
    expect(_banner, findsNothing);
    expect(find.text('Patroli dari dock: Gagal'), findsOneWidget);
    expect(find.text(why), findsOneWidget);
    expect(_back, findsOneWidget);
    // the same end again is no news: it shows 10 s from the change
    robot.push(_fields(nav: 'OFF_PATH', phase: 'failed', message: why));
    await tester.pump(const Duration(milliseconds: 9999));
    expect(_end, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_end, findsNothing);
    robot.push(_fields(nav: 'OFF_PATH', phase: 'failed', message: why));
    await tester.pump();
    expect(_end, findsNothing);

    // cancelled (End): the route instead of the bridge's words, and the way back
    robot.push(_fields(phase: 'returning', docking: 'going'));
    await tester.pump();
    robot.push(_fields(phase: 'cancelled', message: 'ended by nav_stop'));
    await tester.pump();
    expect(find.text('Patroli dari dock: Dibatalkan'), findsOneWidget);
    expect(find.text('ended by nav_stop'), findsNothing);
    expect(find.text(_route), findsOneWidget);
    robot.asked.clear();
    await tester.tap(_back);
    await tester.pump();
    expect(asked, ['Dock ke titik cas?']);
    expect(robot.names, ['dock_start']);
    expect(robot.asked.single.$2, isEmpty);
    expect(_end, findsNothing);

    // on the dock: done, nothing to go back to
    robot.push(_fields(phase: 'docking', docking: 'program'));
    await tester.pump();
    robot.push(_fields(phase: 'docked', docking: 'docked', charging: true));
    await tester.pump();
    expect(find.text('Patroli dari dock: Selesai di dock'), findsOneWidget);
    expect(_back, findsNothing);
    // the next one running takes its place
    robot.push(_fields(phase: 'undocking', docking: 'undocking'));
    await tester.pump();
    expect(_end, findsNothing);
    expect(_banner, findsOneWidget);

    // a new session in the middle: its end is no news there
    robot.disconnect();
    await tester.pump();
    robot.offer(_offer);
    robot.push(_fields(phase: 'failed', message: 'e-stop engaged'));
    await tester.pump();
    expect(_end, findsNothing);
  });

  testWidgets('no "Kembali ke dock" where the robot does not offer dock_start', (tester) async {
    final (robot, c) = await _robot(
      tester,
      commands: [
        for (final command in _offer)
          if (command != 'dock_start') command,
      ],
    );
    await _show(tester, c);
    robot.push(_fields(phase: 'starting'));
    robot.push(_fields(phase: 'failed', message: 'e-stop engaged'));
    await tester.pump();
    expect(find.text('e-stop engaged'), findsOneWidget);
    expect(_back, findsNothing);
  });

  testWidgets('a lost link mid-patrol: the banner from the state, the answer never waited for, '
      'the end told after it', (tester) async {
    final link = MemoryLink(tester, dispose: false, welcome: {'commands': _offer});
    final c = await controllerFor(tester, link.client);
    await _show(tester, c);
    await link.up(mode: 'auto');
    link.state(
      mode: 'auto',
      more: {
        'docking': {'state': 'docked'},
      },
    );
    await link.heard();
    expect(c.fromDock, isTrue);

    // Start: in AUTO already, dock_patrol alone; the robot runs it
    await tester.tap(_start);
    await tester.pump();
    final commands = link.sent.where((s) => s.message['t'] == 'cmd');
    final command = commands.single.message;
    expect(command['name'], 'dock_patrol');
    expect(command['args'], isEmpty);
    link.answer(command['id'] as int, ok: null);
    link.state(
      mode: 'auto',
      more: {
        'docking': {'state': 'undocking'},
        'dock_patrol': {'phase': 'undocking', 'message': '', 'route': _route},
      },
    );
    await link.heard();
    expect(find.byKey(const ValueKey('dock-patrol-undocking')), findsOneWidget);
    expect(c.busy, contains('dock_patrol'));

    // the link goes: the last state stays, and so does the banner
    link.answersLost = true;
    await link.at(link.now + const Duration(seconds: 2));
    expect(link.client.status, LinkStatus.lost);
    expect(find.byKey(const ValueKey('dock-patrol-undocking')), findsOneWidget);
    expect(_endTool, findsOneWidget);

    // back in a new session: the answer went with the old one, and that is no failure
    link.answersLost = false;
    await link.at(link.now + const Duration(seconds: 1));
    expect(link.client.status, LinkStatus.connected);
    expect(c.busy, isEmpty);
    expect(c.toast, isNull);
    link.state(
      mode: 'auto',
      more: {
        'nav': 'FOLLOWING',
        'dock_patrol': {'phase': 'patrolling', 'message': 'lap 1', 'route': _route},
      },
    );
    await link.heard();
    expect(find.text('Patroli  ·  lap 1'), findsOneWidget);
    // nothing chained from here: the one command and its repeats
    expect(commands.map((s) => s.message['name']).toSet(), {'dock_patrol'});
    expect(commands.map((s) => s.message['id']).toSet(), {command['id']});

    // lost again, and the robot is heard again in the same session: on its way back
    link.answersLost = true;
    await link.at(link.now + const Duration(seconds: 2));
    expect(link.client.status, LinkStatus.lost);
    link.answersLost = false;
    link.state(
      mode: 'auto',
      more: {
        'docking': {'state': 'going'},
        'dock_patrol': {'phase': 'returning', 'message': '12.4 m', 'route': _route},
      },
    );
    await link.heard();
    expect(link.client.status, LinkStatus.connected);
    expect(find.text('Kembali ke dock  ·  12.4 m'), findsOneWidget);

    // lost a third time; it docks meanwhile, and the first state of a new session says so
    link.answersLost = true;
    await link.at(link.now + const Duration(seconds: 2));
    expect(link.client.status, LinkStatus.lost);
    link.answersLost = false;
    await link.at(link.now + const Duration(seconds: 1));
    expect(link.client.status, LinkStatus.connected);
    expect(c.dockPatrolEnd, isNull);
    link.state(
      mode: 'auto',
      more: {
        'docking': {'state': 'docked', 'charging': true},
        'dock_patrol': {'phase': 'docked', 'message': '', 'route': _route},
      },
    );
    await link.heard();
    expect(_banner, findsNothing);
    expect(find.text('Patroli dari dock: Selesai di dock'), findsOneWidget);
    expect(_back, findsNothing);
    // and once: the next state is no news
    await link.at(link.now + DriveController.dockPatrolEndFor);
    expect(_end, findsNothing);
    link.state(
      mode: 'auto',
      more: {
        'docking': {'state': 'docked', 'charging': true},
        'dock_patrol': {'phase': 'docked', 'message': '', 'route': _route},
      },
    );
    await link.heard();
    expect(_end, findsNothing);
    expect(link.sent.where((s) => s.message['t'] == 'cmd').map((s) => s.message['name']).toSet(), {
      'dock_patrol',
    });
  });

  testWidgets('the drive screen follows it: the toggle lit on the dock, the banner and End while '
      'it runs, then its end and Start', (tester) async {
    screenAt(tester, const Size(1506, 846));
    final robot = SiteRobot();
    addTearDown(robot.dispose);
    connect(robot, s10Welcome());
    robot.push({
      'localization': 'apriltag "base_map" (auto start)',
      'battery': {'pct': 78.0},
      ..._fields(mode: 'remote'),
    });
    final services = await servicesFor(tester, robot, prefs: {'controller': 'g12'});
    await showScreen(tester, DriveScreen(services: services));
    Tile tile(Finder finder) => tester.widget<Tile>(finder);
    expect(tile(_toggle).active, isFalse);
    expect(tile(_toggle).tooltip, 'Mulai & akhiri di dock');

    // the bar is built again for the robot's state, not only for the operator's taps
    robot.push(_fields(mode: 'remote', docking: 'docked', charging: true));
    await tester.pump();
    expect(tile(_toggle).active, isTrue);
    await tester.tap(_toggle);
    await tester.pump();
    expect(tile(_toggle).active, isFalse);
    await tester.tap(_toggle);
    await tester.pump();
    expect(tile(_toggle).active, isTrue);

    await tester.tap(_start);
    await tester.pump();
    const starts = {'set_mode', 'nav_start', 'dock_patrol', 'dock_stop', 'dock_start'};
    expect(robot.names.where(starts.contains), ['set_mode', 'dock_patrol']);

    robot.push(_fields(docking: 'undocking', phase: 'undocking'));
    await tester.pump();
    expect(find.byKey(const ValueKey('dock-patrol-undocking')), findsOneWidget);
    expect(_start, findsNothing);
    expect(_toggle, findsNothing);
    expect(_endTool, findsOneWidget);
    robot.push(_fields(nav: 'FOLLOWING', phase: 'patrolling', message: 'lap 1'));
    await tester.pump();
    expect(find.text('Patroli  ·  lap 1'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Tile && w.label == 'Jeda'), findsOneWidget);

    await tester.tap(_endTool);
    await tester.pump();
    expect(robot.names.last, 'nav_stop');
    robot.push(_fields(phase: 'cancelled', message: 'ended by nav_stop'));
    await tester.pump();
    expect(find.text('Patroli dari dock: Dibatalkan'), findsOneWidget);
    expect(_back, findsOneWidget);
    expect(_start, findsOneWidget);
    // off the dock now: off
    expect(tile(_toggle).active, isFalse);
    expect(tester.takeException(), isNull);
  });
}
