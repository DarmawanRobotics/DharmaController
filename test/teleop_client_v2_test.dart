import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/wire.dart';
import 'package:flutter_teleop/protocol/v2/apci.dart';
import 'package:flutter_teleop/protocol/v2/key.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/robot_v2.dart';

const keyText = '5c1e0b1f6d0a4c27a3f1e98d2b74c6509e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b';
const otherKey = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

/// Where [needle] starts in [haystack], or -1.
int find(Uint8List haystack, List<int> needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var j = 0;
    while (j < needle.length && haystack[i + j] == needle[j]) {
      j++;
    }
    if (j == needle.length) return i;
  }
  return -1;
}

void main() {
  late RobotV2 robot;
  late TeleopClient client;

  Future<void> start({String password = '', String? busyWith}) async {
    robot = RobotV2(key: parseTeleopKey(keyText)!, password: password)..busyWith = busyWith;
    await robot.start();
    client = TeleopClient()..handheldName = 'pad';
    addTearDown(client.dispose);
    addTearDown(robot.socket.close);
  }

  Future<void> connect({String token = '', String key = keyText}) =>
      client.connect(host: '127.0.0.1', port: robot.socket.port, token: token, key: key);

  Future<void> connected({String token = ''}) async {
    await connect(token: token);
    await until(() => client.status == LinkStatus.connected, what: 'the session');
  }

  test('a session with a key: welcome, state, sticks, a command, a camera frame', () async {
    await start(password: 'secret');
    await connected(token: 'secret');
    expect(client.protocol, 2);
    expect(client.welcome!.name, 'robot');
    expect(client.welcome!.has('estop'), isTrue);
    final hello = robot.of('hello').single;
    expect(hello['name'], 'pad');
    expect(hello['k'], 'secret');
    expect((hello['streams'] as Map)['camera'], isTrue);
    expect(robot.handshakes, 1);

    robot.state();
    await until(() => client.state.remote, what: 'the state');
    expect(client.state.seq, 1);

    client.drive(0.5, 0, -1);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.5 && m['wz'] == -1.0));
    client.ptz(1, -0.5, 0);
    await until(() => robot.of('ptz').any((m) => m['pan'] == 1.0 && m['tilt'] == -0.5));
    client.setStreams(lidar: false);
    await until(() => robot.of('streams').any((m) => m['lidar'] == false));

    final result = client.command('set_mode', {'mode': 'remote'});
    await until(() => robot.of('cmd').isNotEmpty, what: 'the command');
    final command = robot.of('cmd').first;
    expect(command['name'], 'set_mode');
    expect(command['args'], {'mode': 'remote'});
    robot.answer(command['id'], ok: null); // it runs
    await Future<void>.delayed(const Duration(milliseconds: 50));
    robot.answer(command['id'], ok: true, data: {'mode': 'remote'});
    final done = await result;
    expect(done.ok, isTrue);
    expect(done.data, {'mode': 'remote'});

    final failing = client.command('fly');
    await until(() => robot.of('cmd').any((m) => m['name'] == 'fly'));
    robot.answer(robot.of('cmd').last['id'], ok: false, message: 'unknown command');
    final failed = await failing;
    expect(failed.ok, isFalse);
    expect(failed.message, 'unknown command');

    final picture = Uint8List.fromList(List.generate(3000, (i) => i * 7 & 0xFF));
    robot.frame(TypeId.cameraFrame, 1, picture);
    await until(() => client.cameraFrame.value != null, what: 'the camera frame');
    expect(client.cameraFrame.value, picture);

    await until(() => client.rttMs != null, what: 'the round trip');
    expect(robot.of('ping'), isNotEmpty);

    client.disconnect();
    await until(() => robot.of('bye').isNotEmpty, what: 'the end of the session');
  });

  test('nothing the handheld sends can be read on the way', () async {
    await start(password: 'secret');
    await connected(token: 'secret');
    robot.state();
    await until(() => client.state.remote);
    client.drive(0.5, 0, 0);
    unawaited(client.command('set_mode', {'mode': 'remote'}));
    await until(() => robot.of('cmd').isNotEmpty && robot.of('joy').isNotEmpty);

    for (final datagram in robot.datagrams) {
      expect(datagram[0], apciStart);
      expect(Apci.parse(datagram)!.version, protocolVersion);
      for (final word in ['secret', 'pad', 'set_mode', 'remote', 'name', 'joy']) {
        expect(find(datagram, utf8.encode(word)), -1, reason: '"$word" in the clear');
      }
    }
    for (final datagram in robot.sent) {
      expect(find(datagram, utf8.encode('seq')), -1);
    }
  });

  test('another key: refused, and the robot is not asked for a session', () async {
    await start();
    await connect(key: otherKey);
    await until(() => client.status == LinkStatus.denied, what: 'the refusal');
    expect(client.statusDetail, Refused.key);
    expect(robot.of('hello'), isEmpty);
    expect(robot.handshakes, 0);
    expect(client.isLive, isFalse);
  });

  test('the right key and a wrong password: refused', () async {
    await start(password: 'secret');
    await connect(token: 'guess');
    await until(() => client.status == LinkStatus.denied, what: 'the refusal');
    expect(client.statusDetail, Refused.password);
    expect(client.welcome, isNull);
    // nothing but the session open got through
    client.drive(0.5, 0, 0);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(robot.received.map((m) => m['t']).toSet(), {'hello'});
  });

  test('a text that is no key is refused on the spot, and nothing goes out', () async {
    await start();
    for (final text in ['abc', keyText.substring(1), '${keyText}0', 'g${keyText.substring(1)}']) {
      await connect(key: text);
      expect(client.status, LinkStatus.denied, reason: text);
      expect(client.statusDetail, Refused.key);
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(robot.datagrams, isEmpty);
  });

  test('with a key the handheld never speaks v1', () async {
    // a robot of today: it would answer a v1 hello
    final old = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(old.close);
    final heard = <Uint8List>[];
    old.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = old.receive(); d != null; d = old.receive()) {
        heard.add(d.data);
        old.send(utf8.encode('{"t":"welcome","commands":[]}'), d.address, d.port);
      }
    });
    client = TeleopClient();
    addTearDown(client.dispose);
    await client.connect(host: '127.0.0.1', port: old.port, token: 'secret', key: keyText);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(heard.length, greaterThan(1));
    expect(heard.every((d) => d[0] == apciStart), isTrue);
    expect(heard.every((d) => find(d, utf8.encode('secret')) < 0), isTrue);
    expect(client.status, LinkStatus.connecting, reason: 'a v1 welcome is not an answer');
    expect(client.welcome, isNull);
  });

  test('without a key it is v1 as before', () async {
    final old = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(old.close);
    final heard = <String>[];
    old.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = old.receive(); d != null; d = old.receive()) {
        heard.add(utf8.decode(d.data));
        old.send(utf8.encode('{"t":"welcome","commands":[]}'), d.address, d.port);
      }
    });
    client = TeleopClient()..handheldName = 'pad';
    addTearDown(client.dispose);
    await client.connect(host: '127.0.0.1', port: old.port, token: 'secret');
    await until(() => client.status == LinkStatus.connected);
    expect(client.protocol, 1);
    expect(
      heard.first,
      '{"t":"hello","name":"pad","streams":{"camera":true,"lidar":true,"video":false,'
      '"camera_fps":8.0},"k":"secret"}',
    );
  });

  test('another handheld drives: busy, with its name', () async {
    await start(busyWith: 'pad 2');
    await connect();
    await until(() => client.status == LinkStatus.busy, what: 'busy');
    expect(client.statusDetail, 'pad 2');
  });

  test('a refusal that is not for this handshake changes nothing', () async {
    await start();
    robot.deaf = true;
    await connect();
    await until(() => robot.requests.isNotEmpty, what: 'the request');
    final session = robot.requests.first.session;
    Uint8List reject(int session, List<int> rest) =>
        Uint8List.fromList([...Apci.unnumbered(UFunction.startRej, session).encode(), ...rest]);

    robot.sendRaw(reject(session ^ 1, [RejectReason.key]));
    robot.sendRaw(reject(session, []));
    robot.sendRaw(reject(session, [RejectReason.key, 0]));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(client.status, LinkStatus.connecting);

    robot.sendRaw(reject(session, [RejectReason.version]));
    await until(() => client.status == LinkStatus.denied);
    expect(client.statusDetail, Refused.version);
  });

  test('a datagram that comes again or was changed is dropped', () async {
    await start();
    await connected();
    final first = robot.say(
      TypeId.robotState,
      Cause.periodic,
      utf8.encode('{"seq":5,"mode":"remote"}'),
    );
    await until(() => client.state.seq == 5);
    robot.state(seq: 6);
    await until(() => client.state.seq == 6);

    robot.sendRaw(first); // recorded and played again
    final next = robot.sealState(9);
    for (final at in [0, 1, 2, 3, 4, 8, apciSize, next.length - 1]) {
      robot.sendRaw(Uint8List.fromList(next)..[at] ^= 0x01);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(client.state.seq, 6);

    robot.sendRaw(next); // as it was sealed: taken, the changed copies did not use it up
    await until(() => client.state.seq == 9);
  });

  test('after STOP the sticks send nothing but zero until the robot reports the stop', () async {
    await start();
    await connected();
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

    // the robot holds the stop, then releases it: the sticks are the driver's again once they
    // have rested
    robot.state(estop: true);
    await until(() => client.state.estop);
    robot.state();
    await until(() => !client.state.estop);
    robot.received.clear();
    client.drive(0, 0, 0);
    client.drive(0.25, 0, 0);
    await until(() => robot.of('joy').any((m) => m['vx'] == 0.25));
  });

  test('STOP goes out while the link reads lost, over the session that was', () async {
    await start();
    await connected();
    robot.state();
    await until(() => client.state.remote);
    // the robot's telemetry stops and its answers get lost: the handheld no longer hears it
    robot.deaf = true;
    await until(() => client.status == LinkStatus.lost, what: 'the lost link');

    unawaited(client.estop());
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'), what: 'the stop');
    expect(robot.of('joy').last, {'t': 'joy', 'vx': 0.0, 'vy': 0.0, 'wz': 0.0});
    expect(client.status, LinkStatus.lost);
    expect(robot.handshakes, 1);
  });

  test('a lost link comes back by itself as a new session, and STOP is asked again', () async {
    await start();
    await connected();
    robot.state();
    await until(() => client.state.remote);
    final before = robot.requests.first.session;
    robot.deaf = true;
    await until(() => client.status == LinkStatus.lost, what: 'the lost link');
    final stop = client.estop();
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'));
    robot.received.clear();

    robot.deaf = false;
    await until(() => client.status == LinkStatus.connected, what: 'the new session');
    expect(robot.handshakes, 2);
    expect(robot.requests.last.session, isNot(before));
    expect((await stop).message, 'connection reset');
    await until(() => robot.of('cmd').any((m) => m['name'] == 'estop'), what: 'the stop again');
    robot.state();
    await until(() => client.state.seq != 0);
  });

  test('a session that turns out alive is kept: the new handshake is dropped', () async {
    await start();
    await connected();
    robot.state();
    await until(() => client.state.remote);
    robot.hold = true;
    await until(() => client.status == LinkStatus.lost, what: 'the lost link');
    await until(() => robot.handshakes == 2, what: 'the new handshake');

    robot.state(); // the telemetry is back before the answer
    await until(() => client.status == LinkStatus.connected);
    robot.release();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(robot.of('hello').length, 1, reason: 'no second session was opened');
    robot.state();
    await until(() => client.state.seq == 3);
  });

  test('the robot ends the session: the link reads lost', () async {
    await start();
    await connected();
    robot.deaf = true;
    robot.stop();
    await until(() => client.status == LinkStatus.lost);
  });
}
