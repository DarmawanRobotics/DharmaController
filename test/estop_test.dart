import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// A robot on the loopback that answers hello and records what the handheld sends.
class FakeRobot {
  late final RawDatagramSocket socket;
  final received = <Map<String, dynamic>>[];
  InternetAddress? _peer;
  int _peerPort = 0;
  int _seq = 0;

  /// Off: hello goes unanswered, so the session can only come back through state.
  bool answerHello = true;

  Future<void> start() async {
    socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = socket.receive(); d != null; d = socket.receive()) {
        _peer = d.address;
        _peerPort = d.port;
        final message = jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>;
        received.add(message);
        if (message['t'] == 'hello' && answerHello) {
          say({
            't': 'welcome',
            'commands': ['estop'],
          });
        }
      }
    });
  }

  void say(Map<String, Object?> message) =>
      socket.send(utf8.encode(jsonEncode(message)), _peer!, _peerPort);

  void state({bool estop = false}) =>
      say({'t': 'state', 'seq': ++_seq, 'mode': 'remote', 'estop': estop});

  Iterable<Map<String, dynamic>> of(String type) => received.where((m) => m['t'] == type);
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('after STOP the sticks send nothing but zero until the robot reports the stop', () async {
    final robot = FakeRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state();
    await until(() => client.state.remote);

    client.drive(0.5, 0, 0);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.5));

    unawaited(client.estop());
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'));
    robot.received.clear();

    // the stick is still pushed: the drive loop keeps asking for speed
    for (var i = 0; i < 10; i++) {
      client.drive(0.5, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(robot.of('joy'), isNotEmpty);
    expect(robot.of('joy').every((m) => m['vx'] == 0 && m['vy'] == 0 && m['wz'] == 0), isTrue);
  });

  test('STOP goes out while the link reads lost', () async {
    final robot = FakeRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state();
    // the robot's telemetry stops: the handheld no longer hears it
    await until(() => client.status == LinkStatus.lost);

    unawaited(client.estop());
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'));
  });

  test('STOP that timed out while lost goes out again when telemetry comes back', () async {
    final robot = FakeRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state();
    await until(() => client.state.remote);
    client.drive(0.5, 0, 0);

    // the robot hears nothing back from now on, and never answers the stop
    robot.answerHello = false;
    await until(() => client.status == LinkStatus.lost);
    final result = await client.estop();
    expect(result.message, 'timeout');

    // telemetry comes back in the same session (no new welcome)
    robot.received.clear();
    robot.state();
    await until(() => client.status == LinkStatus.connected);
    for (var i = 0; i < 10; i++) {
      client.drive(0.5, 0, 0); // the stick is still pushed
      robot.state();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(robot.of('cmd').where((m) => m['name'] == 'estop'), isNotEmpty);
    expect(robot.of('joy'), isNotEmpty);
    expect(robot.of('joy').every((m) => m['vx'] == 0 && m['vy'] == 0 && m['wz'] == 0), isTrue);
  });

  test('a stick held through the release of the stop does not drive until it rests', () async {
    final robot = FakeRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state(estop: true);
    await until(() => client.state.estop);
    client.drive(0.5, 0, 0); // pushed while the robot holds the stop

    robot.received.clear();
    robot.state();
    await until(() => !client.state.estop);
    for (var i = 0; i < 10; i++) {
      client.drive(0.5, 0, 0); // still pushed after the release
      robot.state();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(robot.of('joy'), isNotEmpty);
    expect(robot.of('joy').every((m) => m['vx'] == 0 && m['vy'] == 0 && m['wz'] == 0), isTrue);

    // let go, push again: now it drives
    client.drive(0, 0, 0);
    client.drive(0.5, 0, 0);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.5));
  });

  test('STOP that timed out while connected goes out again', () async {
    final robot = FakeRobot();
    await robot.start();
    final client = TeleopClient();
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);

    await client.connect(host: '127.0.0.1', port: robot.socket.port, token: '');
    await until(() => client.status == LinkStatus.connected);
    robot.state();
    await until(() => client.state.remote);

    // the telemetry keeps coming, but the robot never answers the stop
    final telemetry = Timer.periodic(const Duration(milliseconds: 100), (_) => robot.state());
    addTearDown(telemetry.cancel);
    final result = await client.estop();
    expect(result.message, 'timeout');
    expect(client.status, LinkStatus.connected);

    robot.received.clear();
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'));
  });
}
