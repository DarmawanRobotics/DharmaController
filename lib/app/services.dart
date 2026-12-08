import '../input/gamepad_input.dart';
import '../input/skydroid_input.dart';
import '../input/sticks.dart';
import '../l10n/l10n.dart';
import '../l10n/refusal_words.dart';
import '../net/discovery.dart';
import '../net/teleop_client.dart';
import '../net/webrtc_video.dart';
import '../net/wire.dart' show Refused;
import 'app_settings.dart';
import 'logo_store.dart';

/// Everything the screens share, created once in main().
class Services {
  Services({
    required this.settings,
    required this.client,
    required this.discovery,
    required this.gamepad,
    required this.video,
    SkydroidInput? skydroid,
    LogoStore? logos,
  }) : skydroid = skydroid ?? SkydroidInput(),
       logos = logos ?? LogoStore() {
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

  /// The vendor's logo file (the System settings).
  final LogoStore logos;

  String t(String key, [Map<String, Object> args = const {}]) => tr(settings.language, key, args);

  /// A refusal of the robot in the handheld's words when the app knows it (the site commands'
  /// busy rule and their like), else as the robot said it.
  String refusal(String message) => refusalText(t, message);

  /// Why the robot refused this handheld, in words: what was wrong and what to do about it.
  (String, String) get deniedWords => switch (client.statusDetail) {
    Refused.key => (t('denied_key'), t('denied_key_hint')),
    Refused.version => (t('denied_version'), t('denied_version_hint')),
    _ => (t('denied'), t('denied_hint')),
  };

  /// Label of a navigation state (falls back to the state name).
  String navLabel(String nav) {
    final label = t('nav_$nav');
    return label.startsWith('nav_') ? nav : label;
  }
}
