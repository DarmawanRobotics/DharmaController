import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/input/sticks.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robot_actions.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_drawer.dart';
import 'package:flutter_teleop/screens/drive/widgets/bottom_bar.dart';
import 'package:flutter_teleop/screens/drive/widgets/docking_banner.dart';
import 'package:flutter_teleop/screens/drive/widgets/gait_menu.dart';
import 'package:flutter_teleop/screens/drive/widgets/mode_switch.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_teleop/widgets/touch_stick.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/loop_robot.dart';

/// The S10 with Dharma's docking.
Welcome s10Docking() => Welcome.fromJson({
  'robot': 's10',
  'commands': ['set_mode', 'robot_command', 'dock_start', 'dock_stop', 'dock_cancel', 'mark_dock'],
  'robot_commands': [
    'stand_up',
    'sit_down',
    'flat_gait',
    'stairs_gait',
    'control_right',
    'emergency_stop',
    'dock',
    'undock',
  ],
});

RobotState docking(String state, {String mode = 'auto', int seq = 1, bool? charging}) =>
    RobotState.fromJson({
      'seq': seq,
      'mode': mode,
      'docking': {'state': state, 'message': '', 'charging': ?charging},
    });

/// Answers like [CommandClient]; the robot's own charging program takes the robot the moment
/// AUTO is asked for.
class _LockingClient extends CommandClient {
  @override
  Future<CommandResult> command(
    String name, [
    Map<String, Object?> args = const {},
    Duration? timeout,
  ]) {
    if (name == 'set_mode') state = docking('program', seq: 9);
    return super.command(name, args);
  }
}

/// A state with a patrol [nav] and a [dock] state.
RobotState patrol(String nav, {String mode = 'remote', String dock = 'program', int seq = 1}) =>
    RobotState.fromJson({
      'seq': seq,
      'mode': mode,
      'nav': nav,
      'docking': {'state': dock},
    });

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  TestWidgetsFlutterBinding.ensureInitialized();

  test('state.docking: program and undocking lock the robot, an unknown state is idle', () {
    expect(RobotState.fromJson({'seq': 1}).docking, isNull);
    expect(RobotState.fromJson({'seq': 1}).dockLocked, isFalse);
    final going = RobotState.fromJson({
      'docking': {'state': 'going', 'message': 'to the charging point'},
    }).docking!;
    expect(going.state, 'going');
    expect(going.message, 'to the charging point');
    expect(going.approaching, isTrue);
    expect(going.locks, isFalse);
    expect(docking('program').dockLocked, isTrue);
    expect(docking('program', charging: true).docking!.charging, isTrue);
    expect(docking('undocking').dockLocked, isTrue);
    for (final free in ['idle', 'going', 'aligning', 'docked', 'failed']) {
      expect(docking(free).dockLocked, isFalse, reason: free);
    }
    expect(docking('warp').docking!.state, 'idle');
    // Dharma's docking commands are the bridge's own, no robot actions
    final welcome = Welcome.fromJson({
      'commands': ['stand_up', 'mark_dock', 'dock_start', 'dock_stop', 'dock_cancel'],
    });
    expect(welcome.robotCommands, ['stand_up']);
  });

  test(
    'no joystick while the robot\'s own program has it, nor after until the sticks rest',
    () async {
      final robot = LoopRobot();
      await robot.start();
      final client = TeleopClient();
      addTearDown(client.dispose);
      addTearDown(robot.socket.close);
      await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
      await until(() => client.status == LinkStatus.connected);

      robot.state(
        mode: 'remote',
        more: {
          'docking': {'state': 'program'},
        },
      );
      await until(() => client.state.dockLocked);
      robot.received.clear();
      client.drive(0.4, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(robot.of('joy'), isEmpty);

      // the program ends with the stick still pushed: nothing but zero until it rests once
      robot.state(
        mode: 'remote',
        more: {
          'docking': {'state': 'idle'},
        },
      );
      await until(() => !client.state.dockLocked);
      client.drive(0.4, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(robot.of('joy').where((m) => m['vx'] != 0), isEmpty);
      client.drive(0, 0, 0);
      client.drive(0.3, 0, 0);
      await until(() => robot.of('joy').any((m) => m['vx'] == 0.3));
    },
  );

  testWidgets('locked: no AUTO / REMOTE, stand, sit, gaits or take control; undock still goes', (
    tester,
  ) async {
    final client = CommandClient();
    final c = await controllerFor(tester, client);
    client.welcome = s10Docking();
    client.state = docking('program');

    c.setMode('remote');
    for (final name in ['stand_up', 'sit_down', 'flat_gait', 'stairs_gait', 'control_right']) {
      await c.runAction(robotAction(name));
    }
    expect(client.asked, isEmpty);
    expect(c.toast?.text, startsWith('Robot di program cas'));

    // leaving the dock and the robot's own commands that do not move it still go
    await c.runAction(robotAction('undock'));
    expect(client.asked.last.$1, 'robot_command');
    expect(client.asked.last.$2, {'name': 'undock'});
    await c.dock('dock_stop');
    expect(client.asked.last.$1, 'dock_stop');

    // free again: the same commands go out
    client.state = docking('idle', seq: 2);
    c.setMode('remote');
    await tester.pump();
    expect(client.asked.last.$1, 'set_mode');
    await c.runAction(robotAction('stand_up'));
    expect(client.asked.last.$2, {'name': 'stand_up'});
  });

  testWidgets('locked: every gait in the menu is off, the vendor\'s and unknown ones too', (
    tester,
  ) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': ['robot_command', 'dock_start'],
      'robot_commands': [
        'stand_up',
        'flat_gait',
        'stairs_gait',
        'basic_gait',
        'stairs_regular_gait',
        'high_obstacle_gait',
        'foo_gait',
        'gait_bar',
      ],
    });
    Future<void> menu() => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SizedBox(width: 300, height: 600, child: GaitMenu(c: c)),
        ),
      ),
    );
    VoidCallback? pressed(String name) =>
        tester.widget<Tile>(find.byKey(ValueKey('gait-$name'))).onPressed;
    final gaits = c.offer.gaits.map((a) => a.name).toList();
    expect(gaits, hasLength(7));

    client.state = docking('program');
    await menu();
    expect(find.text(c.s.t('gait_locked')), findsOneWidget);
    for (final name in gaits) {
      expect(pressed(name), isNull, reason: name);
      expect(c.waits(robotAction(name)), isTrue, reason: name);
      await c.runAction(robotAction(name));
    }
    expect(client.asked, isEmpty);
    expect(c.toast?.text, startsWith('Robot di program cas'));

    // free again: each goes
    client.state = docking('idle', seq: 2);
    await menu();
    for (final name in gaits) {
      expect(pressed(name), isNotNull, reason: name);
    }
    await c.runAction(robotAction('gait_bar'));
    expect(client.asked.single.$2, {'name': 'gait_bar'});
  });

  testWidgets('Dock, Undock and Cancel each ask first', (tester) async {
    final client = CommandClient();
    var answer = false;
    final asked = <String>[];
    final c = await controllerFor(
      tester,
      client,
      confirm: (title, body, action) async {
        asked.add(action);
        return answer;
      },
    );
    client.welcome = s10Docking();
    await c.dock('dock_start');
    expect(client.asked, isEmpty);
    answer = true;
    for (final command in ['dock_start', 'dock_stop', 'dock_cancel']) {
      await c.dock(command);
    }
    expect(client.asked.map((a) => a.$1), ['dock_start', 'dock_stop', 'dock_cancel']);
    expect(client.asked.every((a) => a.$2.isEmpty), isTrue);
    expect(asked, ['Dock', 'Dock', 'Undock', 'Batal']);
  });

  testWidgets('after leaving the dock: push a stick or press Stand up', (tester) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = s10Docking();
    client.state = docking('undocking');
    c.followClient();
    expect(c.toast, isNull);
    client.state = docking('idle', seq: 2);
    c.followClient();
    expect(c.toast?.text, 'Dorong stik atau tekan Berdiri untuk jalan');
  });

  testWidgets('the docking banner: the state, the robot\'s words, cancel on the way, the lock', (
    tester,
  ) async {
    final client = CommandClient();
    final c = await controllerFor(tester, client);
    client.welcome = s10Docking();
    Future<void> show(RobotState state) async {
      client.state = state;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Center(child: DockingBanner(c: c)),
          ),
        ),
      );
    }

    await show(
      RobotState.fromJson({
        'seq': 1,
        'docking': {'state': 'going', 'message': '3.2 m left'},
      }),
    );
    expect(find.text('Menuju titik cas  ·  3.2 m left'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('docking-dock_cancel')));
    await tester.pump();
    expect(client.asked.last.$1, 'dock_cancel');

    await show(docking('program', charging: true));
    expect(find.text('Program cas robot berjalan  ·  Mengisi'), findsOneWidget);
    expect(find.text('Robot tidak bisa digerakkan. STOP membatalkan program cas.'), findsOneWidget);
    expect(find.byKey(const ValueKey('docking-dock_stop')), findsOneWidget);

    await show(docking('idle'));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('field words: slowed with the share kept, blocked only for stop', (tester) async {
    final c = await controllerFor(tester, CommandClient());
    RobotState field(String value, [double? scale]) =>
        RobotState.fromJson({'field': value, 'speed_scale': ?scale});
    expect(ModeSwitch.holdBack(field('stop')), 'blocked');
    expect(ModeSwitch.holdBack(field('limited')), 'slowed');
    expect(ModeSwitch.holdBack(field('blind')), 'sensor');
    expect(field('limited', 0.4).speedScale, 0.4);
    expect(ModeSwitch.holdBackText(c.s, 'slowed', 0.4), 'Diperlambat 40%');
    expect(ModeSwitch.holdBackText(c.s, 'slowed', null), 'Diperlambat');
    expect(ModeSwitch.holdBackText(c.s, 'slowed', 1), 'Diperlambat');
    expect(ModeSwitch.holdBackText(c.s, 'blocked', 0.4), 'Terhalang');
  });

  test('the sticks: an expo curve, and a turn in place stays a pure rotation', () {
    expect(StickFeel.curve(0), 0);
    expect(StickFeel.curve(1), 1);
    expect(StickFeel.curve(-1), -1);
    expect(StickFeel.curve(0.5), closeTo(0.3125, 1e-9));
    // fine near the centre: a fifth of the stick is about a tenth of the speed
    expect(StickFeel.curve(0.2), closeTo(0.104, 1e-9));
    var last = -2.0;
    for (var v = -1.0; v <= 1.0; v += 0.05) {
      final y = StickFeel.curve(v);
      expect(y, greaterThanOrEqualTo(last));
      last = y;
    }
    // turning: a slight forward or sideways push is dropped
    final (forward, right, turn) = StickFeel.shape(0.1, -0.12, 0.8);
    expect((forward, right), (0.0, 0.0));
    expect(turn, StickFeel.curve(0.8));
    // a real push forward while turning stays (a curve), and so does a slight one without a turn
    expect(StickFeel.shape(0.5, 0, 0.8).$1, StickFeel.curve(0.5));
    expect(StickFeel.shape(0.1, 0, 0.05).$1, StickFeel.curve(0.1));
    // the turn alone dominates: an equal push is no turn in place
    expect(StickFeel.shape(0.1, 0, 0.1).$1, StickFeel.curve(0.1));
  });

  test('speed level 2 (60 %) until one is chosen', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = await AppSettings.load();
    expect(settings.gear, 2);
    expect(AppSettings.speedScale[settings.gear - 1], 0.6);
  });

  testWidgets('locked: no patrol start or resume, on the bar or anywhere; pause and end still go', (
    tester,
  ) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': ['set_mode', 'nav_start', 'nav_pause', 'nav_resume', 'nav_stop', 'dock_start'],
    });
    Future<void> bar() => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: BottomBar(c: c, onOpenRoutes: () {}, onOpenPatrol: () {}, onOpenSettings: () {}),
        ),
      ),
    );
    VoidCallback? pressed(String key) => tester
        .widget<Tile>(find.byWidgetPredicate((w) => w is Tile && w.label == c.s.t(key)))
        .onPressed;

    client.state = patrol('NAV_INACTIVE');
    await bar();
    expect(pressed('act_start'), isNull);
    await c.navPrimary();
    client.state = patrol('PAUSED', dock: 'undocking', seq: 2);
    await bar();
    expect(pressed('act_resume'), isNull);
    await c.navPrimary();
    expect(client.asked, isEmpty);
    expect(c.toast?.text, startsWith('Robot di program cas'));

    // a patrol under way: pausing and ending still go
    client.state = patrol('FOLLOWING', mode: 'auto', seq: 3);
    await bar();
    expect(pressed('act_pause'), isNotNull);
    expect(pressed('act_end'), isNotNull);
    await c.navPrimary();
    expect(client.asked.single.$1, 'nav_pause');

    // free again: Start goes, through AUTO
    client.state = patrol('NAV_INACTIVE', dock: 'idle', seq: 4);
    await bar();
    expect(pressed('act_start'), isNotNull);
    await c.navPrimary();
    expect(client.asked.skip(1).map((a) => a.$1), ['set_mode', 'nav_start']);
  });

  testWidgets('a lock that begins while AUTO is asked for keeps the patrol from starting', (
    tester,
  ) async {
    final client = _LockingClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': ['set_mode', 'nav_start', 'dock_start'],
    });
    client.state = patrol('NAV_INACTIVE', dock: 'idle');
    await c.navPrimary();
    expect(client.asked.map((a) => a.$1), ['set_mode']);
    expect(c.toast?.text, startsWith('Robot di program cas'));
  });

  testWidgets('locked: only the motor stop and the robot\'s own dock, undock and charge go', (
    tester,
  ) async {
    final client = CommandClient();
    final c = await controllerFor(tester, client);
    client.welcome = Welcome.fromJson({
      'robot': 'l1w',
      'commands': ['robot_command', 'dock_start'],
      'robot_commands': [
        'sdk_control_right',
        'recovery_stand',
        'balance_stand_mode',
        'move_mode',
        'dance',
        'damp',
        'emergency_stop',
        'charge',
        'undock',
      ],
    });
    client.state = docking('program');
    final moves = [
      'sdk_control_right',
      'recovery_stand',
      'balance_stand_mode',
      'move_mode',
      'dance',
      'damp',
    ];
    for (final name in moves) {
      expect(c.waits(robotAction(name)), isTrue, reason: name);
      await c.runAction(robotAction(name));
    }
    expect(client.asked, isEmpty);
    for (final name in ['emergency_stop', 'charge', 'undock']) {
      expect(c.waits(robotAction(name)), isFalse, reason: name);
      await c.runAction(robotAction(name));
    }
    expect(client.asked.map((a) => a.$2['name']), ['emergency_stop', 'charge', 'undock']);
    client.state = docking('idle', seq: 2);
    expect(c.waits(robotAction('dance')), isFalse);
  });

  testWidgets('a move confirmed after the lock began stays home', (tester) async {
    final client = CommandClient();
    final c = await controllerFor(
      tester,
      client,
      confirm: (_, _, _) async {
        client.state = docking('program', seq: 2); // the robot's own program took it meanwhile
        return true;
      },
    );
    client.welcome = Welcome.fromJson({
      'robot': 'l1w',
      'commands': ['robot_command', 'dock_start'],
      'robot_commands': ['dance'],
    });
    client.state = docking('aligning');
    await c.runAction(robotAction('dance'));
    expect(client.asked, isEmpty);
    expect(c.toast?.text, startsWith('Robot di program cas'));
  });

  testWidgets('the drawer\'s Dock is off while a docking runs; Undock and Cancel stay', (
    tester,
  ) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = s10Docking();
    VoidCallback? pressed(String command) =>
        tester.widget<Tile>(find.byKey(ValueKey('drawer-$command'))).onPressed;
    for (final (state, dock) in [
      ('idle', true),
      ('failed', true),
      ('going', false),
      ('aligning', false),
      ('program', false),
      ('docked', false),
      ('undocking', false),
    ]) {
      client.state = docking(state);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: SizedBox(width: 320, height: 700, child: ActionDrawer(c: c)),
          ),
        ),
      );
      expect(pressed('dock_start') != null, dock, reason: state);
      expect(pressed('dock_stop'), isNotNull, reason: state);
      expect(pressed('dock_cancel'), isNotNull, reason: state);
    }
  });

  testWidgets('a thumb held through the lock does not drive when it ends; it does once lifted', (
    tester,
  ) async {
    final values = <Offset>[];
    Future<void> stick(bool enabled) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: TouchStick(enabled: enabled, onChanged: values.add),
        ),
      ),
    );
    await stick(true);
    final center = tester.getCenter(find.byType(TouchStick));
    final thumb = await tester.startGesture(center);
    await thumb.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(values.last.dy, greaterThan(0));

    // the lock: the knob springs back, and the thumb still on it moves nothing
    await stick(false);
    await tester.pump();
    expect(values.last, Offset.zero);
    await thumb.moveBy(const Offset(0, -5));
    await tester.pump();
    expect(values.last, Offset.zero);

    // the lock ends with the thumb still down: a twitch does not drive
    await stick(true);
    await thumb.moveBy(const Offset(0, -5));
    await tester.pump();
    expect(values.last, Offset.zero);
    await thumb.up();
    await tester.pump();
    expect(values.last, Offset.zero);

    // a new touch drives
    final again = await tester.startGesture(center);
    await again.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(values.last.dy, greaterThan(0));
    await again.up();
  });
}
