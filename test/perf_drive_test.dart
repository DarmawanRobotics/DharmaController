import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_drawer.dart';
import 'package:flutter_teleop/screens/drive/widgets/gait_menu.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/build_probe.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/state_pusher.dart';

/// What the robot says in every state of these tests, apart from where it is.
const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'localization': 'start (identity)',
  'field': 'clear',
  'site': 'mall_a',
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
};

/// The drive screen of a Retroid Pocket, connected to a robot whose states the test sends.
Future<PushClient> _drive(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1334, 750);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'id',
    'main_view': 'map',
    'controller': 'retroid',
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  final client = PushClient()
    ..welcome = Welcome.fromJson({
      'robot': 's10',
      'commands': stackCommands.toList(),
      'robot_commands': ['stand_up', 'sit_down', 'emergency_stop', 'flat_gait', 'stairs_gait'],
    })
    ..status = LinkStatus.connected;
  addTearDown(client.dispose);
  push(client, _state, 1);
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
      home: DriveScreen(services: services),
    ),
  );
  // the first frame's own work (the streams, the camera) settles
  await tester.pump();
  await tester.pump();
  return client;
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('a state that only moves the robot builds the views, not the layout or the bars', (
    tester,
  ) async {
    final client = await _drive(tester);
    BuildProbe.reset();
    final watch = Stopwatch()..start();
    for (var i = 1; i <= 30; i++) {
      push(client, _state, 1, from: i);
      await tester.pump();
    }
    watch.stop();
    debugPrint(
      'perf: 30 pose-only states built '
      '${['drive.layout', 'drive.top', 'drive.bottom', 'drive.map'].map((n) => '$n ${BuildProbe.count(n)}').join(', ')}'
      ' in ${(watch.elapsedMicroseconds / 30 / 1000).toStringAsFixed(2)} ms a state',
    );
    expect(BuildProbe.count('drive.layout'), 0);
    expect(BuildProbe.count('drive.top'), 0);
    expect(BuildProbe.count('drive.bottom'), 0);
    expect(BuildProbe.count('drive.map'), 30);
    expect(BuildProbe.count('drive.camera'), 30);

    // what a bar shows changed: that bar is built again, once; the layout still is not
    BuildProbe.reset();
    push(client, {..._state, 'nav': 'FOLLOWING'}, 1, from: 31);
    await tester.pump();
    expect(BuildProbe.count('drive.bottom'), 1);
    expect(BuildProbe.count('drive.top'), 0);
    expect(BuildProbe.count('drive.layout'), 0);
    expect(find.byWidgetPredicate((w) => w is Tile && w.label == 'Akhiri'), findsOneWidget);

    BuildProbe.reset();
    push(client, {..._state, 'nav': 'FOLLOWING', 'field': 'stop'}, 1, from: 32);
    await tester.pump();
    expect(BuildProbe.count('drive.top'), 1);
    expect(find.text('Terhalang'), findsWidgets);
  });

  testWidgets('a closed drawer is not built; open and sliding shut it is', (tester) async {
    final client = await _drive(tester);
    final more = find.byWidgetPredicate((w) => w is Tile && w.icon == Icons.apps_rounded);
    final close = find.byWidgetPredicate((w) => w is Tile && w.icon == Icons.close_rounded);
    expect(find.byType(GaitMenu, skipOffstage: false), findsNothing);
    expect(find.byType(ActionDrawer, skipOffstage: false), findsNothing);

    // a state of the robot builds neither while closed
    BuildProbe.reset();
    push(client, _state, 1, from: 40);
    await tester.pump();
    expect(find.byType(GaitMenu, skipOffstage: false), findsNothing);

    await tester.tap(find.byKey(const ValueKey('rail-gaits')));
    await tester.pump();
    expect(find.byType(GaitMenu), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(GaitMenu), findsOneWidget);
    // it slid in from beyond the right edge
    expect(tester.getTopLeft(find.byType(GaitMenu)).dx, lessThan(667));

    // closing: still there while it slides shut, gone once it is
    await tester.tap(find.byKey(const ValueKey('rail-gaits')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GaitMenu, skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(GaitMenu, skipOffstage: false), findsNothing);

    // the actions drawer the same
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byType(ActionDrawer), findsOneWidget);
    await tester.tap(close);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ActionDrawer, skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ActionDrawer, skipOffstage: false), findsNothing);
  });

  testWidgets('the link going down still lays the overlay over the screen', (tester) async {
    final client = await _drive(tester);
    expect(find.byKey(const ValueKey('overlay')), findsNothing);
    BuildProbe.reset();
    client.status = LinkStatus.lost;
    client.pushState(client.state);
    await tester.pump();
    expect(BuildProbe.count('drive.layout'), 1);
    expect(find.byKey(const ValueKey('overlay')), findsOneWidget);
  });
}
