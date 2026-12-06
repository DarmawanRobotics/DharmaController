import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A client that remembers the last velocity the screen asked for.
class RecordingClient extends TeleopClient {
  (double, double, double)? last;

  @override
  void drive(double vx, double vy, double wz) {
    last = (vx, vy, wz);
    super.drive(vx, vy, wz);
  }
}

void main() {
  testWidgets('stopping the drive input zeroes the last velocity', (tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = (await tester.runAsync(AppSettings.load))!;
    final client = RecordingClient();
    final services = Services(
      settings: settings,
      client: client,
      discovery: Discovery(),
      gamepad: GamepadInput(),
      video: WebRtcVideo(),
    );
    final controller = DriveController(services, confirm: (_, _, _) async => true);
    addTearDown(controller.dispose);
    addTearDown(client.dispose);

    client.drive(0.5, 0, 0); // the last tick of the sticks before the screen goes
    DriveInput(controller).stop();
    expect(client.last, (0.0, 0.0, 0.0));
  });
}
