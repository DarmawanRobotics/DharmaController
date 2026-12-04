// Drives the app against the dummy robot on this computer and saves what the screens look like
// in build/screenshots. Off in normal test runs; start the dummy first:
//   tool/dummy_robot/run.sh --robot lite3 &
//   flutter test --dart-define=DUMMY=true test/dummy_live_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _enabled = bool.fromEnvironment('DUMMY');
const _port = int.fromEnvironment('DUMMY_PORT', defaultValue: 9870);
final _frame = GlobalKey();

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(() async {
    if (!_enabled) return;
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  testWidgets('drive the dummy robot', skip: !_enabled, (tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'language': 'id',
      'main_view': 'map',
      'controller': 'phone',
    });
    final settings = (await tester.runAsync(AppSettings.load))!;
    final client = TeleopClient()..handheldName = 'live-test';
    final services = Services(
      settings: settings,
      client: client,
      discovery: Discovery(),
      gamepad: GamepadInput(),
      video: WebRtcVideo(),
    );
    await tester.runAsync(() async {
      await client.connect(host: '127.0.0.1', port: _port, token: '');
      for (var i = 0; i < 40 && client.status != LinkStatus.connected; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(client.status, LinkStatus.connected);

    tester.view.physicalSize = const Size(1334, 750);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: DriveScreen(services: services),
        ),
      ),
    );

    Future<void> live(Duration time) async {
      final end = DateTime.now().add(time);
      while (DateTime.now().isBefore(end)) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> save(String name) async {
      await tester.runAsync(() async {
        final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.0);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/screenshots/$name.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await live(const Duration(seconds: 2));
    expect(client.state.seq, greaterThan(5));
    expect(client.lidarPoints.value, isNotNull);
    await save('live_1_map');

    // REMOTE, then drive forward and turn for two seconds
    await tester.runAsync(() => client.setMode('remote'));
    await live(const Duration(milliseconds: 400));
    services.sticks.touch(left: const Offset(0, 1), right: const Offset(0.5, 0));
    await live(const Duration(seconds: 2));
    services.sticks.touch(left: Offset.zero, right: Offset.zero);
    await live(const Duration(milliseconds: 500));
    expect(client.state.pose!.x, greaterThan(0.3));
    await save('live_2_driven');

    await tester.runAsync(() => settings.update(mainView: 'camera'));
    await live(const Duration(seconds: 1));
    await save('live_3_camera');

    // the last camera of the robot (the S10's 360 view), then every action behind More
    final cameras = client.welcome!.cameras;
    if (cameras.length > 1) {
      client.setStreams(cameraName: cameras.last);
      await live(const Duration(milliseconds: 1500));
      expect(client.state.camera, cameras.last);
      if (client.state.ptz != null) {
        // JOY: the touch sticks pan right and zoom in, the robot stays where it is
        final before = client.state.pose!;
        await tester.runAsync(() => client.command('ptz_home'));
        await live(const Duration(milliseconds: 300));
        await tester.tap(find.text('JOY PTZ'));
        await live(const Duration(milliseconds: 300));
        services.sticks.touch(left: const Offset(1, 0.3), right: const Offset(1, 0));
        await live(const Duration(milliseconds: 1200));
        services.sticks.touch(left: Offset.zero, right: Offset.zero);
        await live(const Duration(milliseconds: 600));
        expect(client.state.ptz!.pan, greaterThan(20));
        expect(client.state.ptz!.zoom, greaterThan(1.3));
        expect((client.state.pose!.x - before.x).abs(), lessThan(0.05));
      }
      await save('live_4_camera_last');
    }
    await tester.tap(find.text('LAINNYA'));
    await live(const Duration(milliseconds: 600));
    await save('live_5_actions');
    await tester.tap(find.widgetWithIcon(IconButton, Icons.close_rounded));
    await live(const Duration(milliseconds: 400));

    // the routes on the robot, the newest picked, its shape
    await tester.tap(find.text('RUTE'));
    await live(const Duration(milliseconds: 1500));
    await save('live_6_routes');
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await live(const Duration(milliseconds: 400));

    client.disconnect();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  });
}
