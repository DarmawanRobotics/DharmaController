import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'loop_robot.dart';

/// The two screens the app is made for, in physical pixels at two pixels a dp: a Retroid Pocket
/// (667 x 375 dp) and a Skydroid G12 (960 x 600 dp), both in landscape.
const screenSizes = {'667x375': Size(1334, 750), '960x600': Size(1920, 1200)};

/// The S10's own commands (its driver's), as it says them when it connects.
const s10Commands = [
  'stand_up',
  'sit_down',
  'emergency_stop',
  'control_right',
  'flat_gait',
  'stairs_gait',
  'dock',
  'undock',
];

/// A Lynx S10 behind the Dharma bridge: the stack's commands (sites among them) or [commands],
/// its driver's own, one camera unless [cameras] says.
Map<String, Object?> s10Welcome({List<String>? commands, List<String> cameras = const ['front']}) =>
    {
      'name': 'lynx-s10-01',
      'robot': 's10',
      'commands': commands ?? stackCommands.toList(),
      'robot_commands': s10Commands,
      'cameras': cameras,
      'limits': [1.2, 0.5, 1.5],
    };

/// The screen at [size] (physical pixels, two to a dp), set back after the test.
void screenAt(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
}

/// The app's services in Indonesian, with [prefs] saved before, around [client].
Future<Services> servicesFor(
  WidgetTester tester,
  TeleopClient client, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'id',
    ...prefs,
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  return Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
  );
}

/// [home] in the app's theme.
Future<void> showScreen(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: home));
  // the first frame's own work (the streams, the camera, a first answer) settles
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// The app's own fonts (Barlow, the icons), so that words take the room they take on the
/// handheld: the test font's letters are square, far wider. Once per test file, before the
/// first test.
Future<void> loadAppFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// A connected robot with [welcome].
void connect(CommandClient client, Map<String, Object?> welcome) {
  client
    ..welcome = Welcome.fromJson(welcome)
    ..status = LinkStatus.connected;
}
