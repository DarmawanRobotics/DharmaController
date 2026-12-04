// Runs the client against the dummy robot on this computer over protocol v2: the Dart and the
// Python implementation, on a real socket. Off in normal test runs; start the dummy with a key
// and a password first, then give the test the same two:
//   tool/dummy_robot/run.sh --robot l1w --port 9871 --key <64 hex digits> --token secret &
//   flutter test --dart-define=DUMMY_KEY=<64 hex digits> --dart-define=DUMMY_TOKEN=secret \
//     --dart-define=DUMMY_PORT=9871 test/dummy_live_v2_test.dart

import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/wire.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/robot_v2.dart' show until;

const _key = String.fromEnvironment('DUMMY_KEY');
const _token = String.fromEnvironment('DUMMY_TOKEN');
const _port = int.fromEnvironment('DUMMY_PORT', defaultValue: 9870);
const _enabled = _key != '';

void main() {
  TeleopClient handheld(String name) {
    final client = TeleopClient()..handheldName = name;
    addTearDown(client.dispose);
    return client;
  }

  Future<void> connect(TeleopClient client, {String key = _key, String token = _token}) =>
      client.connect(host: '127.0.0.1', port: _port, token: token, key: key);

  test('drives the dummy robot over a sealed session', skip: !_enabled, () async {
    final client = handheld('live-v2');
    await connect(client);
    await until(() => client.status == LinkStatus.connected, what: 'the session');
    expect(client.protocol, 2);
    expect(client.welcome!.has('estop'), isTrue);
    expect(client.welcome!.limits.length, 3);

    await until(() => client.state.seq > 0, what: 'the state');
    await until(() => client.lidarPoints.value != null, what: 'a lidar scan');
    await until(() => client.cameraFrame.value != null, what: 'a camera frame');
    expect(client.cameraFrame.value!.sublist(0, 2), [0xFF, 0xD8], reason: 'a JPEG');
    await until(() => client.routePoints.value.isNotEmpty, what: 'the route');
    await until(() => client.rttMs != null, what: 'the round trip');

    expect((await client.setMode('remote')).ok, isTrue);
    await until(() => client.state.remote, what: 'REMOTE');
    final from = client.state.pose!;
    for (var i = 0; i < 40; i++) {
      client.drive(0.4, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    final to = client.state.pose!;
    final moved = (to.x - from.x).abs() + (to.y - from.y).abs();
    expect(moved, greaterThan(0.1), reason: 'the sticks reached the robot');

    expect((await client.estop()).ok, isTrue);
    await until(() => client.state.estop, what: 'the stop');
    expect((await client.command('estop_release')).ok, isTrue);
    await until(() => !client.state.estop, what: 'the release');

    final routes = await client.command('list_routes');
    expect(routes.ok, isTrue);
    expect(routes.data, isA<List<dynamic>>());
    expect((await client.command('no_such_command')).ok, isFalse);
    client.drive(0, 0, 0);

    // while it drives, nobody else gets in, with whatever credentials
    final second = handheld('second');
    await connect(second);
    await until(() => second.status == LinkStatus.busy, what: 'busy');
    expect(second.statusDetail, 'live-v2');
    expect(client.status, LinkStatus.connected);
  });

  test('another key is refused', skip: !_enabled, () async {
    final client = handheld('stranger');
    final other = _key.startsWith('0') ? '1${_key.substring(1)}' : '0${_key.substring(1)}';
    await connect(client, key: other);
    await until(() => client.status == LinkStatus.denied, what: 'the refusal');
    expect(client.statusDetail, Refused.key);
  });

  test('the right key with another password is refused', skip: !_enabled, () async {
    final client = handheld('guesser');
    await connect(client, token: '$_token-not');
    await until(() => client.status == LinkStatus.denied, what: 'the refusal');
    expect(client.statusDetail, Refused.password);
  });

  test('a handheld without the key is refused in v1', skip: !_enabled, () async {
    final client = handheld('old');
    await connect(client, key: '');
    await until(() => client.status == LinkStatus.denied, what: 'the refusal');
    expect(client.protocol, 1);
  });
}
