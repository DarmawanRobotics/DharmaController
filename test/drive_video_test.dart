import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/net/whep.dart';
import 'package:flutter_teleop/protocol/welcome.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/screens/connect/widgets/robot_details.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/camera_badges.dart';
import 'package:flutter_teleop/widgets/info_badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A sealed (protocol v2) session with the teleop password, without a robot.
class SealedClient extends TeleopClient {
  /// Each stream selection asked for, as the robot would get it: JPEG frames, WebRTC, camera.
  final asked = <(bool, bool, String)>[];

  @override
  String get token => 'teleop-pass';

  @override
  int get protocol => 2;

  @override
  void setStreams({
    bool? camera,
    bool? lidar,
    bool? video,
    double? fps,
    String? cameraName,
    bool? map,
    bool? field,
    bool? sideCamera,
  }) {
    super.setStreams(
      camera: camera,
      lidar: lidar,
      video: video,
      fps: fps,
      cameraName: cameraName,
      map: map,
      field: field,
      sideCamera: sideCamera,
    );
    asked.add((cameraEnabled, videoEnabled, this.cameraName));
  }
}

/// The video player, not playing: it only remembers what it was asked for.
class RecordingVideo extends WebRtcVideo {
  final asked = <(String?, String, String)>[];

  @override
  void want(Uri? endpoint, String token, {String user = Whep.defaultUser, String camera = ''}) =>
      asked.add((endpoint?.toString(), user, token));
}

/// The video player without WebRTC under it, on the test's clock: an attempt connects until the
/// test plays or fails it.
class FakeVideo extends WebRtcVideo {
  FakeVideo(WidgetTester tester) : super(clock: () => tester.binding.clock.now());

  /// The attempt connecting now, once it has started.
  int attempt = 0;

  @override
  Future<void> open(Uri endpoint, String user, String token, int attempt) async {
    this.attempt = attempt;
  }

  /// The attempt shows its first frame.
  void play() => played(attempt);

  /// The attempt fails (or its picture stalls).
  void breakDown() => failed(attempt, 'connection Failed');
}

/// The real client with a robot in memory, over protocol v1: the robot hears every hello and
/// stream selection, and answers a hello with the welcome the test gives.
class MemoryRobot {
  MemoryRobot(WidgetTester tester) : client = TeleopClient(now: tester.binding.clock.now) {
    client.debugTransmit = _hear;
  }

  final TeleopClient client;

  /// Each hello and stream selection the robot heard, in order: which of the two it was, then
  /// what it asked for: JPEG frames, WebRTC, the camera ('' for the robot's default).
  final asked = <(String, bool, bool, String)>[];

  /// Connects to the robot: the hello goes on the client's first tick.
  Future<void> connect(WidgetTester tester) async {
    await client.connect(host: '127.0.0.1', port: 9870, token: '');
    await tester.pump(Due.tick);
  }

  /// The robot opens the session with [fields] in its welcome.
  void welcome(Map<String, Object?> fields) =>
      client.debugReceive(utf8.encode(jsonEncode({'t': 'welcome', ...fields})));

  void _hear(Uint8List datagram) {
    final message = jsonDecode(utf8.decode(datagram)) as Map<String, dynamic>;
    final kind = message['t'];
    if (kind != 'hello' && kind != 'streams') return;
    final streams = kind == 'hello' ? message['streams'] as Map<String, dynamic> : message;
    asked.add((
      kind as String,
      streams['camera'] as bool,
      streams['video'] as bool,
      streams['camera_name'] as String? ?? '',
    ));
  }
}

/// Finds no robot: the start screen without a network.
class NoDiscovery extends Discovery {
  @override
  Future<void> start({
    required int port,
    List<String> directHosts = const [],
    List<String> sweep = const [],
  }) async {}
}

/// A robot with three cameras, two of them over WebRTC (its MediaMTX needs no credentials).
const robot = {
  'cameras': ['front', 'rear', 'thermal'],
  'video': {
    'host': '10.21.33.103',
    'port': 8889,
    'path': 'video4',
    'paths': {'front': 'video4', 'rear': 'video0'},
    'auth': 'none',
  },
};

/// The same robot without WebRTC: every camera comes as JPEG frames.
const jpegRobot = {
  'cameras': ['front', 'rear', 'thermal'],
};

/// Another robot, with cameras of its own, and WebRTC for its default camera only.
const otherRobot = {
  'cameras': ['visible', 'thermal'],
  'video': {'host': '10.21.33.104', 'port': 8889, 'path': 'visible', 'auth': 'none'},
};

/// The lines printed during the test (the video's timing lines).
final printed = <String>[];

/// The drive screen's controller over [client] and [video], without the screen.
Future<DriveController> drive(WidgetTester tester, TeleopClient client, WebRtcVideo video) async {
  printed.clear();
  final saved = debugPrint;
  debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
  addTearDown(() => debugPrint = saved);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final settings = (await tester.runAsync(AppSettings.load))!;
  final services = Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: video,
  );
  final controller = DriveController(services, confirm: (_, _, _) async => true);
  addTearDown(video.dispose);
  addTearDown(controller.dispose);
  addTearDown(client.dispose);
  return controller;
}

/// [client] is connected to [robot] and the drive screen took the streams; the video's first
/// attempt connects.
Future<void> connect(WidgetTester tester, SealedClient client, DriveController controller) async {
  client.welcome = Welcome.fromJson(robot);
  client.status = LinkStatus.connected;
  controller.syncStreams();
  await tester.pump(); // the attempt reaches the connection
}

void main() {
  testWidgets('a sealed session never hands the teleop password to the video', (tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = (await tester.runAsync(AppSettings.load))!;
    final client = SealedClient();
    final video = RecordingVideo();
    final services = Services(
      settings: settings,
      client: client,
      discovery: Discovery(),
      gamepad: GamepadInput(),
      video: video,
    );
    final controller = DriveController(services, confirm: (_, _, _) async => true);
    addTearDown(controller.dispose);
    addTearDown(client.dispose);

    // the robot's MediaMTX needs no credentials: WebRTC without any
    client.welcome = Welcome.fromJson({
      'video': {'host': '10.21.33.103', 'port': 8889, 'path': 'video4', 'auth': 'none'},
    });
    client.status = LinkStatus.connected;
    controller.syncStreams();
    expect(video.asked.last, ('http://10.21.33.103:8889/video4/whep', '', ''));

    // the session ends: the video stops and is not given the password to stop with
    client.disconnect();
    expect(video.asked.last.$1, isNull);
    expect(video.asked.map((request) => request.$3), isNot(contains('teleop-pass')));
  });

  group('JPEG frames only where WebRTC shows nothing', () {
    testWidgets('none while a first attempt connects, under 2 s; then until a frame plays', (
      tester,
    ) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      await connect(tester, client, controller);
      expect(video.link, VideoLink.connecting);
      expect(client.asked.last, (false, true, 'front'));

      await tester.pump(const Duration(milliseconds: 1999));
      expect(client.cameraEnabled, isFalse);
      // the attempt's 2 s are over without a frame: the JPEG frames show meanwhile
      await tester.pump(const Duration(milliseconds: 1));
      expect(client.asked.last, (true, true, 'front'));

      video.play();
      expect(video.link, VideoLink.playing);
      expect(client.asked.last, (false, true, 'front'));
    });

    testWidgets('none after the first frame', (tester) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      await connect(tester, client, controller);
      await tester.pump(const Duration(milliseconds: 600));
      video.play();
      final asked = client.asked.length;
      await tester.pump(const Duration(seconds: 30));
      expect(client.asked.length, asked); // nothing asked again: no JPEG frames all along
      expect(client.cameraEnabled, isFalse);
      expect(client.videoEnabled, isTrue);
    });

    testWidgets('after a failure, and through the next attempt\'s connecting', (tester) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      await connect(tester, client, controller);
      await tester.pump(const Duration(milliseconds: 900));
      video.breakDown();
      expect(video.link, VideoLink.failed);
      expect(client.asked.last, (true, true, 'front'));

      final asked = client.asked.length;
      await tester.pump(const Duration(seconds: 2)); // the pause after a first failure
      expect(video.link, VideoLink.connecting);
      await tester.pump(const Duration(seconds: 3)); // past the new attempt's own 2 s
      expect(client.asked.length, asked); // the JPEG frames all along: the view never goes black
      expect(client.cameraEnabled, isTrue);

      // it fails again, and the one after it plays
      video.breakDown();
      await tester.pump(const Duration(seconds: 5));
      expect(video.link, VideoLink.connecting);
      expect(client.asked.length, asked);
      video.play();
      expect(client.asked.last, (false, true, 'front'));
    });

    testWidgets('for a camera without a path, and from a robot without WebRTC', (tester) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      await connect(tester, client, controller);
      expect(client.asked.last, (false, true, 'front'));

      controller.pickCamera('thermal');
      expect(video.link, VideoLink.off);
      expect(client.asked.last, (true, false, 'thermal'));

      // no welcome.video at all: every camera comes as JPEG frames
      client.welcome = Welcome.fromJson({
        'cameras': ['front', 'rear', 'thermal'],
      });
      controller.pickCamera('front');
      expect(video.link, VideoLink.off);
      expect(client.asked.last, (true, false, 'front'));
    });

    testWidgets('a camera picked goes out once, without JPEG frames before its WebRTC tried', (
      tester,
    ) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      await connect(tester, client, controller);
      video.breakDown(); // the front camera's WebRTC failed: its JPEG frames show
      expect(client.asked.last, (true, true, 'front'));

      List<(bool, bool, String)> pick(String camera) {
        final asked = client.asked.length;
        controller.pickCamera(camera);
        return client.asked.sublist(asked);
      }

      expect(pick('rear'), [(false, true, 'rear')]);
      expect(video.link, VideoLink.connecting);
      expect(pick('thermal'), [(true, false, 'thermal')]);
      expect(pick('front'), [(false, true, 'front')]);
      await tester.pump();
      video.play();
      // from a playing camera to another one over WebRTC: only the camera changes
      expect(pick('rear'), [(false, true, 'rear')]);
    });

    testWidgets('the badge says how the picture comes', (tester) async {
      final client = SealedClient();
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);
      String? badge() => (videoBadge(controller) as InfoBadge?)?.text;
      await connect(tester, client, controller);
      expect(badge(), 'WebRTC…'); // no JPEG frames asked for yet
      await tester.pump(JpegFallback.patience);
      expect(badge(), 'JPEG · WebRTC…');
      video.breakDown();
      expect(badge(), 'JPEG');
      await tester.pump(const Duration(seconds: 2));
      expect(badge(), 'JPEG · WebRTC…'); // the next attempt, with the JPEG frames meanwhile
      controller.pickCamera('thermal');
      expect(badge(), 'JPEG');
    });
  });

  testWidgets('one timing line per WebRTC attempt, at its first frame or its failure', (
    tester,
  ) async {
    final client = SealedClient();
    final video = FakeVideo(tester);
    final controller = await drive(tester, client, video);
    await connect(tester, client, controller);
    await tester.pump(const Duration(milliseconds: 700));
    video.breakDown();
    expect(printed, ['[timing] video cam=front path=video4 ice_ms=- first_frame_ms=- jpeg=0']);

    await tester.pump(const Duration(seconds: 2)); // the next attempt, with the JPEG frames
    await tester.pump(const Duration(milliseconds: 450));
    video.play();
    expect(printed.last, '[timing] video cam=front path=video4 ice_ms=- first_frame_ms=450 jpeg=1');

    video.breakDown(); // its picture stalls: no line of its own
    controller.pickCamera('rear');
    await tester.pump(const Duration(milliseconds: 300));
    controller.pickCamera('front'); // the rear camera's attempt neither played nor failed: none
    await tester.pump(const Duration(milliseconds: 2500));
    video.play();
    expect(printed, hasLength(3));
    expect(
      printed.last,
      '[timing] video cam=front path=video4 ice_ms=- first_frame_ms=2500 jpeg=1',
    );
  });

  group('no JPEG frames before the welcome', () {
    testWidgets('a hello asks for none; the selection after the welcome for those needed', (
      tester,
    ) async {
      final memory = MemoryRobot(tester);
      final client = memory.client;
      final video = FakeVideo(tester);
      final controller = await drive(tester, client, video);

      // a robot that offers WebRTC for the camera: no JPEG frames at all
      await memory.connect(tester);
      memory.welcome(robot);
      expect(memory.asked, [('hello', false, false, ''), ('streams', false, true, 'front')]);

      // the app goes to the background and comes back: the resume's hello asks for none either
      memory.asked.clear();
      controller.suspend();
      controller.resume();
      await tester.pump(Due.tick);
      memory.welcome(robot);
      expect(memory.asked, [('hello', false, false, 'front'), ('streams', false, true, 'front')]);

      // a robot without WebRTC: its JPEG frames right at its welcome
      memory.asked.clear();
      await memory.connect(tester);
      memory.welcome(jpegRobot);
      expect(memory.asked, [('hello', false, false, 'front'), ('streams', true, false, 'front')]);

      // its telemetry stops: the hellos while the link is lost keep what the session asked for
      memory.asked.clear();
      await tester.pump(const Duration(seconds: 2));
      expect(client.status, LinkStatus.lost);
      expect(memory.asked, [('hello', true, false, 'front')]);
    });

    for (final (robotIs, welcome, selection) in [
      ('without WebRTC: its JPEG frames', jpegRobot, ('streams', true, false, 'front')),
      ('with WebRTC: none of them', robot, ('streams', false, true, 'front')),
    ]) {
      testWidgets('from the start screen, at the welcome, before the drive screen is built; '
          'a robot $robotIs', (tester) async {
        SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
        final settings = (await tester.runAsync(AppSettings.load))!;
        final memory = MemoryRobot(tester);
        final video = FakeVideo(tester);
        final services = Services(
          settings: settings,
          client: memory.client,
          discovery: NoDiscovery(),
          gamepad: GamepadInput(),
          video: video,
        );
        addTearDown(video.dispose);
        addTearDown(memory.client.dispose);
        await tester.pumpWidget(
          MaterialApp(home: ConnectScreen(services: services, autoConnect: false)),
        );

        tester.widget<RobotDetails>(find.byType(RobotDetails)).onConnect();
        await tester.pump(Due.tick);
        expect(memory.asked, [('hello', false, false, '')]);

        memory.welcome(welcome);
        expect(find.byType(DriveScreen), findsNothing);
        expect(memory.asked, [('hello', false, false, ''), selection]);
      });
    }
  });

  group('a robot switch', () {
    /// [memory]'s client on the first robot, where the operator picks its rear camera; then the
    /// session ends and the client connects to [otherRobot]. What the robot heard from then on.
    Future<List<(String, bool, bool, String)>> switchRobots(
      WidgetTester tester,
      MemoryRobot memory,
      DriveController controller,
    ) async {
      await memory.connect(tester);
      memory.welcome(robot);
      controller.pickCamera('rear');
      expect(memory.asked.last.$4, 'rear');
      memory.client.disconnect();

      memory.asked.clear();
      await memory.connect(tester);
      memory.welcome(otherRobot);
      return List.of(memory.asked);
    }

    testWidgets('a camera the robot does not have: its first one, over its WebRTC', (tester) async {
      final memory = MemoryRobot(tester);
      final video = FakeVideo(tester);
      final controller = await drive(tester, memory.client, video);

      // the hello still names the camera of the robot before; the selection after the welcome
      // names this robot's first one, which its WebRTC carries
      expect(await switchRobots(tester, memory, controller), [
        ('hello', false, false, 'rear'),
        ('streams', false, true, 'visible'),
      ]);
      expect(controller.offer.camera?.id, 'visible');
      expect(video.link, VideoLink.connecting);
    });

    testWidgets('the first camera goes out also when no stream changes', (tester) async {
      final memory = MemoryRobot(tester);
      final controller = await drive(tester, memory.client, FakeVideo(tester));
      // the camera off: neither JPEG frames nor WebRTC before or after the welcome
      await tester.runAsync(() => controller.s.settings.update(video: false));

      expect(await switchRobots(tester, memory, controller), [
        ('hello', false, false, 'rear'),
        ('streams', false, false, 'visible'),
      ]);
    });
  });
}
