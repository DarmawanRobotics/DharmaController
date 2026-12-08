import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/app_settings.dart';
import 'app/services.dart';
import 'input/gamepad_input.dart';
import 'net/discovery.dart';
import 'net/link_lock.dart';
import 'net/teleop_client.dart';
import 'net/webrtc_video.dart';
import 'robots/robots.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await loadRobots();
  final services = Services(
    settings: await AppSettings.load(),
    client: TeleopClient(),
    discovery: Discovery(),
    gamepad: GamepadInput()..start(),
    video: WebRtcVideo(),
  );
  // the Wi-Fi out of power save while a robot is connected
  LinkLock(services.client);
  // which handheld this is: the G12, a Retroid Pocket or any phone
  await services.skydroid.probe();
  services.settings.detected = detectController(
    model: services.skydroid.model,
    skydroidDevice: services.skydroid.device,
  );
  // the G12's own sticks, when the SDK is built in and this is a Skydroid handheld; when the G12
  // is the chosen controller, also when the SDK does not know the handheld's model
  void startSkydroid() =>
      unawaited(services.skydroid.start(force: services.settings.controller == Controller.g12));
  startSkydroid();
  services.settings.addListener(startSkydroid);
  runApp(TeleopApp(services: services));
}
