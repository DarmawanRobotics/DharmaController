import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/welcome.dart';
import 'package:flutter_teleop/robots/robot_actions.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/widgets/mode_switch.dart';
import 'package:flutter_teleop/protocol/robot_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/loop_robot.dart';

void main() {
  test('the sticks drive as soon as the robot answers set_mode remote', () async {
    final robot = LoopRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state();
    await until(() => client.state.seq != 0);
    client.drive(0.4, 0, 0); // pushed in AUTO: nothing goes out, over several ticks either
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(robot.of('joy'), isEmpty);

    final result = await client.setMode('remote');
    expect(result.ok, isTrue);
    // no state saying REMOTE yet: the joystick goes out anyway
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.4));
    expect(client.state.remote, isFalse);
  });

  test('a stick change goes out at once, and the joystick repeats at 50 Hz', () async {
    final robot = LoopRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state(mode: 'remote');
    await until(() => client.state.remote);
    final telemetry = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => robot.state(mode: 'remote'),
    );
    addTearDown(telemetry.cancel);

    // two changes right after each other: the later one goes out, within 10 ms of the last
    // joystick (the first may go at once, or the later one replaces it in the trailing send)
    client.drive(0.1, 0, 0);
    client.drive(0.2, 0, 0);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.2));

    robot.received.clear();
    await Future<void>.delayed(const Duration(seconds: 1));
    // 50 at 50 Hz; a loaded test machine gets fewer, never more than the old 20 of 20 Hz
    expect(robot.of('joy').length, greaterThan(35));
  });

  test('an unanswered STOP goes out every 20 ms', () async {
    final robot = LoopRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    final telemetry = Timer.periodic(const Duration(milliseconds: 100), (_) => robot.state());
    addTearDown(telemetry.cancel);
    await until(() => client.state.seq != 0);

    unawaited(client.estop());
    await Future<void>.delayed(const Duration(milliseconds: 400));
    // 20 at 50 Hz; the old 250 ms gave 2
    expect(robot.of('cmd').where((m) => m['name'] == 'estop').length, greaterThan(14));
  });

  test('the due rule: with ticks 19-21 ms apart the joystick and a STOP go on every tick', () {
    // 10 s of ticks 19, 20 or 21 ms apart (seeded), while driving. Whole milliseconds make the
    // bounds below exact; with finer spacing their upper ends would be 1 ms higher.
    final random = Random(37);
    final start = DateTime.utc(2026, 12, 9);
    final end = start.add(const Duration(seconds: 10));
    final ticks = <DateTime>[];
    for (var t = start; ;) {
      t = t.add(Duration(milliseconds: 19 + random.nextInt(3)));
      if (t.isAfter(end)) break;
      ticks.add(t);
    }

    // what goes out on each tick, as the client's tick asks it; each command went first at start
    var lastJoy = DateTime.fromMillisecondsSinceEpoch(0);
    final joys = <DateTime>[];
    final sent = {
      for (final kind in ['stop', 'command', 'running']) kind: [start],
    };
    for (final now in ticks) {
      if (Due.joy(now, lastJoy)) joys.add(lastJoy = now);
      for (final MapEntry(key: kind, value: times) in sent.entries) {
        if (Due.command(now, times.last, estop: kind == 'stop', running: kind == 'running')) {
          times.add(now);
        }
      }
    }
    List<int> gaps(List<DateTime> times) => [
      for (var i = 1; i < times.length; i++) times[i].difference(times[i - 1]).inMilliseconds,
    ];

    expect(joys, ticks, reason: 'a joystick on every tick');
    expect(joys.length / 10, greaterThanOrEqualTo(49), reason: 'joysticks a second');
    expect(sent['stop']!.skip(1), ticks, reason: 'an unanswered STOP on every tick');
    expect(gaps(sent['command']!), everyElement(inInclusiveRange(240, 260)));
    expect(gaps(sent['command']!).length, greaterThanOrEqualTo(38));
    expect(gaps(sent['running']!), everyElement(inInclusiveRange(990, 1010)));
    expect(gaps(sent['running']!).length, greaterThanOrEqualTo(9));
  });

  testWidgets('a robot that offers robot_command gets the driver command inside it', (
    tester,
  ) async {
    final client = CommandClient();
    final c = await controllerFor(tester, client);

    client.welcome = Welcome.fromJson({
      'commands': ['set_mode', 'robot_command'],
      'robot_commands': ['stand_up', 'dock'],
    });
    await c.runAction(robotAction('stand_up'));
    expect(client.asked.last.$1, 'robot_command');
    expect(client.asked.last.$2, {'name': 'stand_up'});

    // without it the bare name, as before
    client.welcome = Welcome.fromJson({
      'commands': ['set_mode'],
      'robot_commands': ['stand_up'],
    });
    await c.runAction(robotAction('stand_up'));
    expect(client.asked.last.$1, 'stand_up');
    expect(client.asked.last.$2, const <String, Object?>{});
  });

  testWidgets('dock and undock ask first and are never on the rail', (tester) async {
    setRobots(File('assets/robots.json').readAsStringSync());
    final client = CommandClient();
    final c = await controllerFor(tester, client);
    expect(robotAction('dock').confirm, isTrue);
    expect(robotAction('undock').confirm, isTrue);
    expect(robotAction('flat_gait').label('id'), 'Gait datar');

    client.welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': ['robot_command'],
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
    });
    // the S10's own profile: its rail, its gaits in their own menu, dock and undock behind More
    expect(c.offer.profile.id, 's10');
    expect(c.offer.railActions.map((a) => a.name), ['stand_up', 'sit_down', 'control_right']);
    expect(c.offer.gaits.map((a) => a.name), ['flat_gait', 'stairs_gait']);
    final more = {
      for (final (id, actions) in c.offer.moreActions) id: actions.map((a) => a.name).toList(),
    };
    expect(more, {
      'system': ['emergency_stop'],
      'charge': ['dock', 'undock'],
    });

    // with Dharma's own docking the robot's dock and undock are the advanced way
    client.welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': ['robot_command', 'dock_start', 'dock_stop', 'dock_cancel'],
      'robot_commands': ['stand_up', 'sit_down', 'control_right', 'dock', 'undock'],
    });
    expect(c.offer.moreActions.map((group) => group.$1), ['advanced']);
  });

  testWidgets('obstacle avoidance off in REMOTE: asked first, then remote_avoidance', (
    tester,
  ) async {
    final client = CommandClient();
    final c = await controllerFor(tester, client);
    client.welcome = Welcome.fromJson({
      'commands': ['set_mode', 'remote_avoidance'],
    });
    client.state = RobotState.fromJson({'seq': 1, 'mode': 'remote', 'field': 'clear'});
    expect(c.avoidanceOff, isFalse);
    await c.setAvoidance(false);
    expect(client.asked.last.$1, 'remote_avoidance');
    expect(client.asked.last.$2, {'on': false});

    client.state = RobotState.fromJson({'seq': 2, 'mode': 'remote', 'field': 'off'});
    expect(c.avoidanceOff, isTrue);
    // in AUTO a field that is off is no REMOTE avoidance switched off
    client.state = RobotState.fromJson({'seq': 3, 'mode': 'auto', 'field': 'off'});
    expect(c.avoidanceOff, isFalse);
  });

  test('why the robot does not move, from its protective field', () {
    RobotState field(String f) => RobotState.fromJson({'field': f});
    expect(ModeSwitch.holdBack(field('stop')), 'blocked');
    expect(ModeSwitch.holdBack(field('limited')), 'slowed');
    expect(ModeSwitch.holdBack(field('stale')), 'sensor');
    expect(ModeSwitch.holdBack(field('blind')), 'sensor');
    expect(ModeSwitch.holdBack(field('clear')), isNull);
    expect(ModeSwitch.holdBack(field('off')), isNull);
  });
}
