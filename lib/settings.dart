import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/build_config.dart';
import 'input/gamepad_input.dart';
import 'input/skydroid_input.dart';
import 'input/sticks.dart';
import 'l10n/l10n.dart';
import 'net/discovery.dart';
import 'net/teleop_client.dart';
import 'net/webrtc_video.dart';
import 'robots/robots.dart';

export 'robots/robots.dart' show Controller, ControllerInfo, RobotProfile;

/// Handheld settings, kept on the device. The connection part is hidden behind three taps on
/// the version; the rest is under the gear while driving.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static const defaultPort = 9870;

  /// Share of the robot's speed limits per speed level.
  static const speedScale = [0.3, 0.6, 1.0];

  final SharedPreferencesWithCache _prefs;

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    );
    return AppSettings._(prefs);
  }

  /// The robot driven last.
  RobotProfile get robot => robotById(_prefs.getString('robot') ?? 'lite3');

  /// The robot set in the admin settings, or null: the one whose network the Wi-Fi is on.
  RobotProfile? get chosenRobot {
    final id = _prefs.getString('robot_choice');
    for (final robot in robots) {
      if (robot.id == id) return robot;
    }
    return null;
  }

  /// The address of [robot].
  String get host => hostOf(robot);

  /// The address of a robot model: its own from the admin settings, else its default.
  String hostOf(RobotProfile robot) {
    final own = _prefs.getString('host_${robot.id}') ?? '';
    return own.isEmpty ? robot.host : own;
  }

  int get port => _prefs.getInt('port') ?? defaultPort;

  /// The PIN of the admin settings (robot, controller, addresses, token): the one set there,
  /// else the one built in with --dart-define=ADMIN_PIN, else 1234.
  String get adminPin {
    final own = _prefs.getString('admin_pin') ?? '';
    return own.isNotEmpty ? own : const String.fromEnvironment('ADMIN_PIN', defaultValue: '1234');
  }

  /// One token for every robot: the admin settings', else the one built in.
  String get token {
    final own = _prefs.getString('token') ?? '';
    return own.isEmpty ? builtInToken : own;
  }

  /// The handheld this app found itself on at start (see [detectController]).
  Controller detected = Controller.phone;

  /// The controller chosen by hand, or null: the detected one.
  Controller? get chosenController {
    final name = _prefs.getString('controller');
    for (final c in Controller.values) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// The handheld in use: chosen by hand, else detected.
  Controller get controller => chosenController ?? detected;

  /// The name the robot shows for this handheld (busy messages, logs).
  String get handheldName {
    final own = (_prefs.getString('name') ?? '').trim();
    // a controller's default name kept from before is no name of its own
    final defaults = {for (final c in Controller.values) c.shortName};
    return own.isEmpty || defaults.contains(own) ? controller.shortName : own;
  }

  String get language => _prefs.getString('language') ?? 'id';

  /// Camera video from the robot, and the rate of the JPEG fallback.
  bool get video => _prefs.getBool('camera') ?? true;
  double get cameraFps => _prefs.getDouble('camera_fps') ?? 12;

  /// How solid the panels over the picture are: 0.3 (see through) .. 1 (solid).
  double get panelOpacity => (_prefs.getDouble('panel_opacity') ?? 0.65).clamp(0.3, 1.0);

  /// Lidar returns drawn on the map.
  bool get lidar => _prefs.getBool('map') ?? true;

  /// How the lidar points are coloured: height, range or mono.
  String get lidarColor => _prefs.getString('lidar_color') ?? 'height';

  /// Older scans fade out behind the newest (a trail of the last few).
  bool get lidarTrail => _prefs.getBool('lidar_trail') ?? true;

  /// The big view: 'camera' or 'map'; the other one is the small box.
  String get mainView => _prefs.getString('main_view') ?? 'camera';

  /// Hold R1 to drive with the gamepad sticks.
  bool get deadman => _prefs.getBool('deadman') ?? false;

  /// The robot computer's CPU, GPU and memory use on the drive screen (for development).
  bool get showLoad => _prefs.getBool('show_load') ?? true;

  /// The robot's trip meter (distance, speeds) on the drive screen.
  bool get showTrip => _prefs.getBool('show_trip') ?? true;

  /// Inspection time of a stop point marked from the handheld, seconds.
  double get stopDwell => _prefs.getDouble('dwell') ?? 10;

  /// Speed level 1..3, see [speedScale].
  int get gear => _gear(_prefs.getInt('gear') ?? 1);

  /// The Skydroid channels (1-based) of forward, right and turn right; the left stick drives
  /// and strafes, the right stick turns.
  List<int> get skydroidChannels {
    final parts = (_prefs.getString('h12_channels') ?? '2,1,3').split(',');
    final values = parts.map(int.tryParse).whereType<int>().toList();
    return values.length == 3 && values.every((c) => c >= 1 && c <= 16) ? values : const [2, 1, 3];
  }

  /// Whether each of [skydroidChannels] is reversed.
  List<bool> get skydroidInvert {
    final text = _prefs.getString('h12_invert') ?? '000';
    return text.length == 3
        ? [for (final c in text.split('')) c == '1']
        : const [false, false, false];
  }

  static int _gear(int value) => value < 1 ? 1 : (value > 3 ? 3 : value);

  Future<void> update({
    String? robot,
    String? robotChoice,
    String? adminPin,
    Map<String, String>? hosts,
    Controller? controller,
    bool autoController = false,
    String? lidarColor,
    double? panelOpacity,
    bool? lidarTrail,
    int? port,
    String? token,
    String? handheldName,
    String? language,
    bool? video,
    double? cameraFps,
    bool? lidar,
    String? mainView,
    bool? deadman,
    bool? showLoad,
    bool? showTrip,
    double? stopDwell,
    int? gear,
    List<int>? skydroidChannels,
    List<bool>? skydroidInvert,
  }) async {
    final writes = <Future<void>>[
      if (robot != null) _prefs.setString('robot', robot),
      if (robotChoice != null) _prefs.setString('robot_choice', robotChoice),
      if (adminPin != null && RegExp(r'^\d{4,6}$').hasMatch(adminPin))
        _prefs.setString('admin_pin', adminPin),
      if (hosts != null)
        for (final MapEntry(key: id, value: host) in hosts.entries)
          _prefs.setString('host_$id', host.trim()),
      if (controller != null) _prefs.setString('controller', controller.name),
      if (autoController) _prefs.remove('controller'),
      if (lidarColor != null) _prefs.setString('lidar_color', lidarColor),
      if (panelOpacity != null) _prefs.setDouble('panel_opacity', panelOpacity.clamp(0.3, 1.0)),
      if (lidarTrail != null) _prefs.setBool('lidar_trail', lidarTrail),
      if (port != null) _prefs.setInt('port', port),
      if (token != null) _prefs.setString('token', token),
      if (handheldName != null) _prefs.setString('name', handheldName.trim()),
      if (language != null) _prefs.setString('language', language),
      if (video != null) _prefs.setBool('camera', video),
      if (cameraFps != null) _prefs.setDouble('camera_fps', cameraFps),
      if (lidar != null) _prefs.setBool('map', lidar),
      if (mainView != null) _prefs.setString('main_view', mainView),
      if (deadman != null) _prefs.setBool('deadman', deadman),
      if (showLoad != null) _prefs.setBool('show_load', showLoad),
      if (showTrip != null) _prefs.setBool('show_trip', showTrip),
      if (stopDwell != null) _prefs.setDouble('dwell', stopDwell),
      if (gear != null) _prefs.setInt('gear', _gear(gear)),
      if (skydroidChannels != null && skydroidChannels.length == 3)
        _prefs.setString('h12_channels', skydroidChannels.join(',')),
      if (skydroidInvert != null && skydroidInvert.length == 3)
        _prefs.setString('h12_invert', skydroidInvert.map((b) => b ? '1' : '0').join()),
    ];
    // the cache holds the new values already: apply them now, the disk catches up
    notifyListeners();
    await Future.wait(writes);
  }
}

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
