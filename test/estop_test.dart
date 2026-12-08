import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/input/skydroid_input.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/screens/drive/drive_input.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_rail.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/estop_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart' show GamepadButton;
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart' show controllerFor;
import 'support/memory_link.dart';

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

/// The time of the press [phase] before a tick of [link] (0: just before it), at least one tick
/// from now.
Duration pressBefore(MemoryLink link, int phase) {
  final tick = Duration(milliseconds: (link.now.inMilliseconds ~/ 20 + 2) * 20);
  return tick - (phase == 0 ? const Duration(microseconds: 1) : Duration(milliseconds: phase));
}

/// The STOP commands of [link] from [press] on, in whole milliseconds after it.
List<int> stopsAfter(MemoryLink link, Duration press, {int within = 50}) => [
  for (final stop in link.stops)
    if (stop.at >= press && stop.at - press < Duration(milliseconds: within))
      (stop.at - press).inMilliseconds,
];

/// A client that only notes what pressed STOP.
class PressClient extends TeleopClient {
  PressClient(this.log);

  final List<String> log;

  @override
  Future<CommandResult> estop({StopSource source = StopSource.screen}) {
    log.add('estop ${source.name}');
    return Future.value(const CommandResult(true, 'e-stop engaged', null, true));
  }
}

/// A gamepad whose button presses the test makes.
class PadInput extends GamepadInput {
  final pad = StreamController<GamepadButton>.broadcast();

  @override
  Stream<GamepadButton> get presses => pad.stream;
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

  testWidgets('STOP at every tick phase: 0, 5 and 10 ms, then two ticks; one id, five counters', (
    tester,
  ) async {
    for (var phase = 0; phase < 20; phase++) {
      final link = MemoryLink(tester, v2: true);
      await link.up();
      final press = pressBefore(link, phase);
      await link.at(press);
      unawaited(link.client.estop());
      await link.at(press + const Duration(milliseconds: 60));

      // the first tick 10 ms or more after the first send, and the one after it
      final t1 = phase >= 10 ? phase : phase + 20;
      expect(stopsAfter(link, press), [0, 5, 10, t1, t1 + 20], reason: 'phase $phase');
      final stops = [
        for (final stop in link.stops)
          if (stop.at >= press && stop.at - press < const Duration(milliseconds: 50)) stop,
      ];
      expect(stops.map((s) => s.message['id']).toSet(), hasLength(1), reason: 'one id');
      expect(stops.map((s) => s.counter).toSet(), hasLength(5), reason: 'five counters');
      // a zero joystick right before the send at 0 and each copy
      for (final ms in [0, 5, 10]) {
        final at = press + Duration(milliseconds: ms);
        final zeroFirst = [
          for (var i = 1; i < link.sent.length; i++)
            if (link.sent[i].at == at &&
                link.sent[i].message['name'] == 'estop' &&
                link.sent[i - 1].at == at &&
                link.sent[i - 1].message['t'] == 'joy' &&
                link.sent[i - 1].message['vx'] == 0 &&
                link.sent[i - 1].message['vy'] == 0 &&
                link.sent[i - 1].message['wz'] == 0)
              i,
        ];
        expect(zeroFirst, isNotEmpty, reason: 'phase $phase, $ms ms');
      }
      link.close();
    }
  });

  testWidgets('no copy once the robot answered the STOP: running or ended', (tester) async {
    for (final (ok, after, sends) in [
      (null, 2, [0]),
      (null, 7, [0, 5]),
      (true, 2, [0]),
      (true, 7, [0, 5]),
    ]) {
      final link = MemoryLink(tester);
      await link.up();
      final press = pressBefore(link, 15);
      await link.at(press);
      unawaited(link.client.estop());
      final id = link.stops.last.message['id'] as int;
      await link.at(press + Duration(milliseconds: after));
      link.answer(id, ok: ok, message: ok == true ? 'e-stop engaged' : '');
      await link.at(press + const Duration(milliseconds: 100));
      expect(stopsAfter(link, press, within: 100), sends, reason: '$ok after $after ms');
      link.close();
    }
  });

  testWidgets('a newer press stops the copies of the press before', (tester) async {
    final link = MemoryLink(tester);
    await link.up();
    await link.at(const Duration(milliseconds: 61));
    unawaited(link.client.estop());
    final first = link.stops.last.message['id'];
    await link.at(const Duration(milliseconds: 64));
    unawaited(link.client.estop());
    final second = link.stops.last.message['id'];
    expect(second, isNot(first));
    // up to the tick at 80, which sends both again
    await link.at(const Duration(milliseconds: 80));
    List<int> sendsOf(Object? id) => [
      for (final stop in link.stops)
        if (stop.message['id'] == id && stop.at < const Duration(milliseconds: 80))
          stop.at.inMilliseconds,
    ];
    expect(sendsOf(first), [61], reason: 'no copy at 66 or 71');
    expect(sendsOf(second), [64, 69, 74]);
  });

  testWidgets('with the first k sends of a STOP lost, the (k+1)-th arrives first', (tester) async {
    for (var k = 0; k <= 4; k++) {
      final link = MemoryLink(tester);
      await link.up();
      var lost = 0;
      link.lose = (m) => m['name'] == 'estop' && lost++ < k;
      final press = pressBefore(link, 7);
      await link.at(press);
      unawaited(link.client.estop());
      await link.at(press + const Duration(milliseconds: 50));

      const schedule = [0, 5, 10, 27, 47];
      expect(stopsAfter(link, press), schedule);
      final stops = link.stops.where((s) => s.at >= press).toList();
      final first = stops.indexWhere((s) => !s.lost);
      expect(first, k);
      expect((stops[first].at - press).inMilliseconds, schedule[k]);
      link.close();
    }
  });

  testWidgets('100 STOPs at random phases with 30% lost: at least 98 arrive within 50 ms', (
    tester,
  ) async {
    final random = Random(17);
    final link = MemoryLink(tester);
    await link.up();
    link.lose = (_) => random.nextDouble() < 0.3;
    var arrived = 0;
    for (var i = 0; i < 100; i++) {
      link.state(); // the telemetry keeps the link up
      await link.at(link.now + Duration(microseconds: random.nextInt(20000)));
      final press = link.now;
      unawaited(link.client.estop());
      await link.at(press + const Duration(milliseconds: 60));
      final stops = link.stops.where((s) => s.at >= press).toList();
      expect(stopsAfter(link, press), hasLength(5), reason: 'press $i');
      if (stops.any((s) => !s.lost && s.at - press <= const Duration(milliseconds: 50))) {
        arrived++;
      }
      // ends the press: the robot heard a later resend
      link.answer(stops.first.message['id'] as int, ok: true, message: 'e-stop engaged');
    }
    expect(arrived, greaterThanOrEqualTo(98));
  });

  testWidgets('STOP goes out before the haptic and the toast; one haptic, each trigger named', (
    tester,
  ) async {
    final log = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') log.add('haptic');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final gamepad = PadInput();
    addTearDown(gamepad.pad.close);
    final c = await controllerFor(tester, PressClient(log), gamepad: gamepad);
    // a toast when a new one goes up: the controller notifies again while one shows
    Object? shown;
    c.addListener(() {
      final toast = c.toast;
      if (toast != null && !identical(toast, shown)) log.add('toast');
      shown = toast;
    });
    final input = DriveInput(c)..start();
    addTearDown(input.stop);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 70, height: 400, child: ActionRail(c: c)),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(EStopButton));
    await tester.pump();
    expect(log, ['estop screen', 'haptic', 'toast']);
    expect(c.toast?.text, c.s.t('estop_sent'));

    log.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(log, ['estop keyboard', 'haptic', 'toast']);

    // the G12's event notifies the controller before key B stops: the keyboard's toast, still
    // up, is no new one
    log.clear();
    final b = SkydroidInput.keyChannels[SkydroidKey.b]!;
    c.s.skydroid.onEvent([
      for (var channel = 1; channel <= 10; channel++) channel == b ? 1950 : 1500,
    ]);
    await tester.pump();
    expect(log, ['estop key', 'haptic', 'toast']);

    // gamepad B, through the drive input as a pad's press comes (a microtask later)
    log.clear();
    gamepad.pad.add(GamepadButton.b);
    await tester.pump();
    expect(log, ['estop gamepad', 'haptic', 'toast']);
  });
}
