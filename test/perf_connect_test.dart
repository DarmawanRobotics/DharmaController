import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/build_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/state_pusher.dart';

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('the robot\'s states leave the connect page alone; its link status does not', (
    tester,
  ) async {
    // wide enough for the test font, whose letters are all as wide as they are high
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'language': 'id',
    });
    final settings = (await tester.runAsync(AppSettings.load))!;
    final client = PushClient()..status = LinkStatus.connected;
    addTearDown(client.dispose);
    final services = Services(
      settings: settings,
      client: client,
      discovery: Discovery(),
      gamepad: GamepadInput(),
      video: WebRtcVideo(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ConnectScreen(services: services, autoConnect: false),
      ),
    );
    await tester.pump();

    // the drive screen would be over the page: the robot sends its states, ten a second
    BuildProbe.reset();
    for (var i = 0; i < 30; i++) {
      push(client, const {'mode': 'remote'}, 1, from: i);
      await tester.pump();
    }
    debugPrint('perf: 30 states built connect.page ${BuildProbe.count('connect.page')} times');
    expect(BuildProbe.count('connect.page'), 0);

    // the link changes: the page shows it
    client
      ..status = LinkStatus.busy
      ..statusDetail = 'operator-2';
    client.pushState(client.state);
    await tester.pump();
    expect(BuildProbe.count('connect.page'), 1);
    expect(find.text('Robot sedang dikendalikan handheld lain: operator-2'), findsOneWidget);
  });
}
