import 'dart:convert';
import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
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

  /// Sends a state: [mode] and any [more] fields (`docking`, `field`, ...).
  void state({String mode = 'auto', Map<String, Object?> more = const {}}) =>
      say({'t': 'state', 'seq': ++_seq, 'mode': mode, ...more});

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
  Future<CommandResult> command(
    String name, [
    Map<String, Object?> args = const {},
    Duration? timeout,
  ]) {
    asked.add((name, args));
    return Future.value(const CommandResult(true, 'ok', null, true));
  }
}

/// A drive controller on [client]; every confirmation answers yes unless [confirm] says (and
/// [confirmLoss], for one that loses something; [confirm] when not given). [gamepad]: one whose
/// presses the test makes.
Future<DriveController> controllerFor(
  WidgetTester tester,
  TeleopClient client, {
  Future<bool> Function(String title, String body, String action)? confirm,
  Future<bool> Function(String title, String body, String action)? confirmLoss,
  GamepadInput? gamepad,
}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final settings = (await tester.runAsync(AppSettings.load))!;
  final services = Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: gamepad ?? GamepadInput(),
    video: WebRtcVideo(),
  );
  final controller = DriveController(
    services,
    confirm: confirm ?? (_, _, _) async => true,
    confirmLoss: confirmLoss,
  );
  addTearDown(controller.dispose);
  addTearDown(client.dispose);
  return controller;
}
