import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_teleop/net/steady_clock.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/apci.dart';
import 'package:flutter_teleop/protocol/v2/key.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_test/flutter_test.dart';

import 'robot_v2.dart';

/// A datagram the client sent: when (from [MemoryLink.start]), what it said (as the v1 message
/// it would be), its v2 counter, and whether the network lost it.
typedef Sent = ({Duration at, Map<String, dynamic> message, int? counter, bool lost});

/// The client on the test's fake time with the robot in memory, for the timing tests.
///
/// Every datagram the client sends is kept with the fake time it went at, and reaches the robot
/// at once unless [lose] loses it. What the robot sends reaches the client right after, as a
/// microtask (the network takes no time), unless [answersLost]. Protocol v1, whose datagrams the
/// test can read before it loses them; or v2 through [RobotV2], without losses.
///
/// The `[timing]` lines of the client's timing log go to [timing], not to the console.
///
/// [dispose]: the link disposes the client when the test ends; not when a drive controller of the
/// test does (controllerFor in loop_robot.dart).
///
/// The client reads the wall clock: the fake time, moved by [wallStep]. [steady]: it counts time
/// as the app does instead, through the client's default clock, which the link swaps for a
/// [SteadyClock] started on that wall clock until the test ends.
///
/// [welcome]: what the robot says when it takes a session, over v1 and v2 alike (its
/// `commands`, `layers`, `controllers`, ...); by default estop and set_mode, and estop_release
/// over v1.
class MemoryLink {
  MemoryLink(
    this.tester, {
    this.v2 = false,
    bool dispose = true,
    bool steady = false,
    Map<String, Object?>? welcome,
  }) : _welcome =
           welcome ??
           {
             'commands': ['estop', 'estop_release', 'set_mode'],
           } {
    final clock = tester.binding.clock;
    DateTime wall() => clock.now().add(wallStep);
    final from = clock.now();
    if (steady) {
      final saved = TeleopClient.debugSteady;
      TeleopClient.debugSteady = SteadyClock(
        wall: wall,
        elapsed: () => clock.now().difference(from),
      );
      addTearDown(() => TeleopClient.debugSteady = saved);
    }
    client = (steady ? TeleopClient() : TeleopClient(now: wall))..debugTransmit = _transmitted;
    if (v2) _robot = RobotV2(key: parseTeleopKey(_key)!, out: _toClient, welcome: welcome);
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => message != null && message.startsWith('[timing]')
        ? timing.add(message)
        : print(message, wrapWidth: wrapWidth);
    addTearDown(() => debugPrint = print);
    if (dispose) addTearDown(close);
  }

  static const _key = '5c1e0b1f6d0a4c27a3f1e98d2b74c6509e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b';

  final WidgetTester tester;
  final bool v2;
  late final TeleopClient client;
  RobotV2? _robot;

  /// The robot of a v2 link (null over v1): what it sends besides a plain state.
  RobotV2? get robotV2 => _robot;

  /// What the robot says when it takes a session; a test may change it between sessions.
  Map<String, Object?> get welcome => _robot?.welcome ?? _welcome;
  set welcome(Map<String, Object?> value) {
    _welcome = value;
    _robot?.welcome = value;
  }

  Map<String, Object?> _welcome;

  /// When the client's tick timer started (the last [connect]): its ticks come at whole multiples
  /// of 20 ms from here.
  late DateTime start;

  /// What the client sent, in order.
  final sent = <Sent>[];

  /// The lines of the client's timing log, in order.
  final timing = <String>[];

  /// Loses a datagram of the client while this says so (v1).
  bool Function(Map<String, dynamic> message)? lose;

  /// The robot's datagrams do not reach the client.
  bool answersLost = false;

  /// How far the wall clock is off the fake time: a test steps it, as network time or a change
  /// by hand does. The fake time, and the times of [sent], go on.
  Duration wallStep = Duration.zero;

  int _seq = 0;
  int _frame = 0;
  bool _closed = false;

  /// The fake time now, from [start].
  Duration get now => tester.binding.clock.now().difference(start);

  /// The STOP commands (E1) the client sent.
  Iterable<Sent> get stops =>
      sent.where((s) => s.message['t'] == 'cmd' && s.message['name'] == 'estop');

  /// The joysticks the client sent.
  Iterable<Sent> get joys => sent.where((s) => s.message['t'] == 'joy');

  /// Starts connecting to the robot at [host]: the hello goes on the first tick.
  Future<void> connect({String host = '127.0.0.1'}) async {
    await client.connect(host: host, port: 9870, token: '', key: v2 ? _key : '');
    start = tester.binding.clock.now();
  }

  /// Connects to the robot at [host], opens the session on the first tick and sends a state in
  /// [mode]: in REMOTE the sticks drive.
  Future<void> up({String mode = 'remote', String host = '127.0.0.1'}) async {
    await connect(host: host);
    await tester.pump(Due.tick);
    expect(client.status, LinkStatus.connected);
    state(mode: mode);
    await tester.pump();
  }

  /// Lets the fake time run to [time] from [start]; every timer due by then fires in order.
  Future<void> at(Duration time) => tester.pump(time - now);

  /// What the robot just sent reaches the client, and a frame shows what it changed. (A bare
  /// `pump()` draws no frame when none was due before the datagrams arrived.)
  Future<void> heard() => tester.pump(Duration.zero);

  /// The robot's state; [more]: any other fields (`docking`, `layers`, ...). v2 sends it in
  /// REMOTE.
  void state({String mode = 'remote', bool estop = false, Map<String, Object?> more = const {}}) {
    final robot = _robot;
    if (robot != null) return robot.state(estop: estop, more: more);
    _say({'t': 'state', 'seq': ++_seq, 'mode': mode, 'estop': estop, ...more});
  }

  /// A frame of a stream in segments (v2): the map, a field view, ...; the segments in [lose]
  /// are lost on the way.
  void frame(TypeId type, int number, Uint8List payload, {Set<int> lose = const {}}) {
    final robot = _robot;
    assert(robot != null, 'v2 only');
    robot!.frame(type, number, payload, lose: lose);
  }

  /// A camera frame of the robot, in one piece (v1).
  void cameraFrame() {
    assert(_robot == null, 'v1 only');
    final header = ByteData(headerSize)
      ..setUint8(4, streamCamera)
      ..setUint32(5, ++_frame, Endian.little)
      ..setUint16(9, 0, Endian.little)
      ..setUint16(11, 1, Endian.little);
    final datagram = header.buffer.asUint8List()..setAll(0, 'PSH1'.codeUnits);
    _toClient(Uint8List.fromList([...datagram, 0xFF, 0xD8, 0xFF, 0xD9]));
  }

  /// The robot ends the session.
  void bye() {
    final robot = _robot;
    if (robot != null) return robot.stop();
    _say({'t': 'bye'});
  }

  /// The robot's answer to the command [id]: [ok] null says it runs it, else how it ended, with
  /// its [data] when given.
  void answer(int id, {required bool? ok, String message = '', Object? data}) {
    final robot = _robot;
    if (robot != null) return robot.answer(id, ok: ok, message: message, data: data);
    _say({'t': 'ack', 'id': id, 'ok': ok, 'msg': message, 'data': ?data});
  }

  void close() {
    if (_closed) return;
    _closed = true;
    client.dispose();
  }

  void _transmitted(Uint8List datagram) {
    final at = now;
    final robot = _robot;
    if (robot != null) {
      assert(lose == null, 'v2 loses nothing: the robot reads what it takes');
      final message = robot.take(datagram);
      if (message != null) {
        sent.add((at: at, message: message, counter: Apci.parse(datagram)!.counter, lost: false));
      }
      return;
    }
    final message = jsonDecode(utf8.decode(datagram)) as Map<String, dynamic>;
    final lost = lose?.call(message) ?? false;
    sent.add((at: at, message: message, counter: null, lost: lost));
    if (!lost && message['t'] == 'hello') _say({..._welcome, 't': 'welcome'});
  }

  void _say(Map<String, Object?> message) => _toClient(utf8.encode(jsonEncode(message)));

  void _toClient(Uint8List datagram) {
    if (answersLost) return;
    scheduleMicrotask(() {
      if (!_closed) client.debugReceive(datagram);
    });
  }
}
