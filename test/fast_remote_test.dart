import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/welcome.dart';
import 'package:flutter_teleop/robots/robot_actions.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/widgets/mode_switch.dart';
import 'package:flutter_teleop/protocol/robot_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A robot on the loopback (protocol v1) that records what the handheld sends, with when.
class LoopRobot {
  late final RawDatagramSocket socket;
  final received = <(DateTime, Map<String, dynamic>)>[];
  InternetAddress? _peer;
  int _peerPort = 0;
  int _seq = 0;

  /// Answers `set_mode` (and nothing else; a STOP stays unanswered).
  bool answerSetMode = true;

  Future<void> start() async {
    socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = socket.receive(); d != null; d = socket.receive()) {
        _peer = d.address;
        _peerPort = d.port;
        final message = jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>;
        received.add((DateTime.now(), message));
        if (message['t'] == 'hello') {
          say({
            't': 'welcome',
            'commands': ['estop', 'set_mode'],
          });
        }
        if (message['t'] == 'cmd' && message['name'] == 'set_mode' && answerSetMode) {
          say({'t': 'ack', 'id': message['id'], 'ok': true, 'msg': 'mode'});
        }
      }
    });
  }

  void say(Map<String, Object?> message) =>
      socket.send(utf8.encode(jsonEncode(message)), _peer!, _peerPort);

  void state({String mode = 'auto'}) => say({'t': 'state', 'seq': ++_seq, 'mode': mode});

  Iterable<Map<String, dynamic>> of(String type) =>
      received.map((r) => r.$2).where((m) => m['t'] == type);
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A client that remembers the commands it was asked to run, without a robot.
class CommandClient extends TeleopClient {
  final asked = <(String, Map<String, Object?>)>[];

  @override
  Future<CommandResult> command(String name, [Map<String, Object?> args = const {}]) {
    asked.add((name, args));
    return Future.value(const CommandResult(true, 'ok', null, true));
  }
}

Future<DriveController> controllerFor(WidgetTester tester, TeleopClient client) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final settings = (await tester.runAsync(AppSettings.load))!;
  final services = Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
  );
  final controller = DriveController(services, confirm: (_, _, _) async => true);
  addTearDown(controller.dispose);
  addTearDown(client.dispose);
  return controller;
}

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
    client.drive(0.4, 0, 0); // pushed in AUTO: nothing goes out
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

    // two changes right after each other both go out (no 25 ms gate any more)
    client.drive(0.1, 0, 0);
    client.drive(0.2, 0, 0);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.2));
    expect(robot.of('joy').any((m) => m['vx'] == 0.1), isTrue);

    robot.received.clear();
    await Future<void>.delayed(const Duration(seconds: 1));
    // 50 at 50 Hz; a loaded test machine gets fewer, never more than the old 20 of 20 Hz
    expect(robot.of('joy').length, greaterThan(25));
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
    expect(robot.of('cmd').where((m) => m['name'] == 'estop').length, greaterThan(8));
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
    final rail = c.offer.basicActions.map((a) => a.name);
    expect(rail, isNot(contains('dock')));
    expect(rail, isNot(contains('undock')));
    final more = [for (final (_, actions) in c.offer.moreActions) ...actions.map((a) => a.name)];
    expect(more, containsAll(['dock', 'undock']));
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
    expect(ModeSwitch.holdBack(field('limited')), 'blocked');
    expect(ModeSwitch.holdBack(field('stale')), 'sensor');
    expect(ModeSwitch.holdBack(field('blind')), 'sensor');
    expect(ModeSwitch.holdBack(field('clear')), isNull);
    expect(ModeSwitch.holdBack(field('off')), isNull);
  });
}
