import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/net/whep.dart';
import 'package:flutter_teleop/protocol/welcome.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A sealed (protocol v2) session with the teleop password, without a robot.
class SealedClient extends TeleopClient {
  @override
  String get token => 'teleop-pass';

  @override
  int get protocol => 2;
}

/// The video player, not playing: it only remembers what it was asked for.
class RecordingVideo extends WebRtcVideo {
  final asked = <(String?, String, String)>[];

  @override
  void want(Uri? endpoint, String token, {String user = Whep.defaultUser}) =>
      asked.add((endpoint?.toString(), user, token));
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
}
