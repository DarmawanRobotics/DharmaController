import '../input/gamepad_input.dart';
import '../input/skydroid_input.dart';
import '../input/sticks.dart';
import '../l10n/l10n.dart';
import '../net/discovery.dart';
import '../net/teleop_client.dart';
import '../net/webrtc_video.dart';
import 'app_settings.dart';

/// Everything the screens share, created once in main().
class Services {
  Services({
    required this.settings,
    required this.client,
    required this.discovery,
    required this.gamepad,
    required this.video,
    SkydroidInput? skydroid,
  }) : skydroid = skydroid ?? SkydroidInput() {
    sticks = Sticks(skydroid: this.skydroid, gamepad: gamepad);
  }

  final AppSettings settings;
  final TeleopClient client;
  final Discovery discovery;
  final GamepadInput gamepad;

  /// The Skydroid G12's own sticks and keys (its SDK in the build).
  final SkydroidInput skydroid;

  /// The drive sticks: the G12's, a gamepad's, the touch screen's or the keyboard's.
  late final Sticks sticks;

  /// The robot camera over WebRTC, when the robot offers it.
  final WebRtcVideo video;

  String t(String key, [Map<String, Object> args = const {}]) => tr(settings.language, key, args);

  /// Label of a navigation state (falls back to the state name).
  String navLabel(String nav) {
    final label = t('nav_$nav');
    return label.startsWith('nav_') ? nav : label;
  }
}
