import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../robots/robots.dart';
import 'branding.dart';
import 'build_config.dart';

export '../robots/robots.dart' show Controller, ControllerInfo, RobotProfile;
export 'branding.dart' show Brand;

/// Handheld settings, kept on the device. The connection part is hidden behind three taps on
/// the version; the rest is under the gear while driving.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static const defaultPort = 9870;

  /// Share of the robot's speed limits per speed level.
  static const speedScale = [0.3, 0.6, 1.0];

  /// The keys of the display and control settings, which [resetDisplayAndControl] clears: the
  /// look, the panels, the camera and its rate, the lidar and its colours and trail, the main
  /// view, the dead-man key, the figures and warnings on screen, the speed level and the G12's
  /// stick channels and their reversal.
  static const displayAndControlKeys = [
    'look',
    'panel_opacity',
    'camera',
    'camera_fps',
    'map',
    'lidar_color',
    'lidar_trail',
    'main_view',
    'deadman',
    'show_load',
    'show_trip',
    'show_warnings',
    'gear',
    'h12_channels',
    'h12_invert',
  ];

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

  /// The key of protocol v2 (64 hex digits, docs/protocol-v2.md): the admin settings', else the
  /// one built in. With one the link is sealed and never falls back; empty: protocol v1.
  String get key {
    final own = _prefs.getString('key') ?? '';
    return own.isEmpty ? builtInKey : own;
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

  /// The look: 'light' (paper white, for outdoors) or 'dark'.
  String get look => _prefs.getString('look') == 'dark' ? 'dark' : 'light';

  /// Camera video from the robot, and the rate of the JPEG fallback.
  bool get video => _prefs.getBool('camera') ?? true;
  double get cameraFps => _prefs.getDouble('camera_fps') ?? 12;

  /// How solid the panels over the picture are: [minPanelOpacity] (see through, still read in
  /// the sun) .. 1 (solid). A value saved below it before reads as it.
  double get panelOpacity => (_prefs.getDouble('panel_opacity') ?? 0.9).clamp(minPanelOpacity, 1.0);

  /// The least solid the panels over the picture are: below it their words are lost on a bright
  /// picture.
  static const minPanelOpacity = 0.6;

  /// Lidar returns drawn on the map.
  bool get lidar => _prefs.getBool('map') ?? true;

  /// How the lidar points are coloured: height, range or mono.
  String get lidarColor => _prefs.getString('lidar_color') ?? 'height';

  /// Older scans fade out behind the newest (a trail of the last few).
  bool get lidarTrail => _prefs.getBool('lidar_trail') ?? true;

  /// Whether the map of the robot [robot] (a robot's id) shows its layer [layer] (`lidar`,
  /// `map`, `field`), where the robot offers it: on until switched off on that robot's map,
  /// remembered per robot. The live scan also needs [lidar].
  bool layerOn(String robot, String layer) => _prefs.getBool('layer_${layer}_$robot') ?? true;

  /// Switches the layer [layer] of [robot]'s map on or off ([layerOn]).
  Future<void> setLayer(String robot, String layer, bool on) async {
    final write = _prefs.setBool('layer_${layer}_$robot', on);
    // the cache holds the new value already: apply it now, the disk catches up
    notifyListeners();
    await write;
  }

  /// The big view: 'camera' or 'map'; the other one is the small box.
  String get mainView => _prefs.getString('main_view') ?? 'camera';

  /// Hold R1 to drive with the gamepad sticks.
  bool get deadman => _prefs.getBool('deadman') ?? false;

  /// The robot computer's CPU, GPU and memory use on the drive screen (for development).
  bool get showLoad => _prefs.getBool('show_load') ?? true;

  /// The robot's trip meter (distance, speeds) on the drive screen.
  bool get showTrip => _prefs.getBool('show_trip') ?? true;

  /// Warnings over the drive screen: obstacle avoidance off, no sticks. Off, the buttons and the
  /// status bar still mark them; the e-stop always shows.
  bool get showWarnings => _prefs.getBool('show_warnings') ?? true;

  /// Inspection time of a stop point marked from the handheld, seconds.
  double get stopDwell => _prefs.getDouble('dwell') ?? 10;

  /// Speed level 1..3, see [speedScale]; 2 (60 %) until one is chosen.
  int get gear => _gear(_prefs.getInt('gear') ?? 2);

  /// The Skydroid channels (1-based) of forward, right and turn right. By default the G12's left
  /// stick drives (channel 3) and strafes (channel 4), the right stick turns (channel 1).
  List<int> get skydroidChannels {
    final parts = (_prefs.getString('h12_channels') ?? '3,4,1').split(',');
    final values = parts.map(int.tryParse).whereType<int>().toList();
    return values.length == 3 && values.every((c) => c >= 1 && c <= 16) ? values : const [3, 4, 1];
  }

  /// Whether each of [skydroidChannels] is reversed.
  List<bool> get skydroidInvert {
    final text = _prefs.getString('h12_invert') ?? '000';
    return text.length == 3
        ? [for (final c in text.split('')) c == '1']
        : const [false, false, false];
  }

  /// The vendor's name the app wears (the System settings, behind the admin PIN): trimmed, at
  /// most [Brand.maxName] characters; [Brand.defaultVendor] unless the vendor set one.
  String get vendorName {
    final own = Brand.cleanName(_prefs.getString('vendor_name') ?? '');
    return own.isEmpty ? Brand.defaultVendor : own;
  }

  /// The vendor's logo: the absolute path of its file in the app's support folder, or empty for
  /// the built-in logo (none was set, or its file is gone).
  String get vendorLogo {
    final path = _prefs.getString('vendor_logo') ?? '';
    return path.isNotEmpty && File(path).existsSync() ? path : '';
  }

  /// The brand the app wears now: the vendor's name and logo.
  Brand get brand => Brand(vendor: vendorName, logo: vendorLogo);

  static int _gear(int value) => value < 1 ? 1 : (value > 3 ? 3 : value);

  /// Back to Dharma's name and built-in logo. The vendor's logo file is the caller's to delete.
  Future<void> resetVendor() => update(vendorName: '', vendorLogo: '');

  /// The display and control settings back to their defaults ([displayAndControlKeys]). The
  /// connection (robot, addresses, port, token, key), the controller, the admin PIN, the
  /// handheld's name, the vendor, the language and the patrol settings stay as they are.
  Future<void> resetDisplayAndControl() async {
    final removals = [for (final key in displayAndControlKeys) _prefs.remove(key)];
    // the cache has forgotten them already: apply the defaults now, the disk catches up
    notifyListeners();
    await Future.wait(removals);
  }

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
    String? key,
    String? handheldName,
    String? language,
    String? look,
    bool? video,
    double? cameraFps,
    bool? lidar,
    String? mainView,
    bool? deadman,
    bool? showLoad,
    bool? showTrip,
    bool? showWarnings,
    double? stopDwell,
    int? gear,
    List<int>? skydroidChannels,
    List<bool>? skydroidInvert,
    String? vendorName,
    String? vendorLogo,
  }) async {
    // an empty vendor name or the default one is no name of the vendor's own
    final vendor = vendorName == null ? null : Brand.cleanName(vendorName);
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
      if (panelOpacity != null)
        _prefs.setDouble('panel_opacity', panelOpacity.clamp(minPanelOpacity, 1.0)),
      if (lidarTrail != null) _prefs.setBool('lidar_trail', lidarTrail),
      if (port != null) _prefs.setInt('port', port),
      if (token != null) _prefs.setString('token', token),
      if (key != null) _prefs.setString('key', key.trim()),
      if (handheldName != null) _prefs.setString('name', handheldName.trim()),
      if (language != null) _prefs.setString('language', language),
      if (look != null) _prefs.setString('look', look),
      if (video != null) _prefs.setBool('camera', video),
      if (cameraFps != null) _prefs.setDouble('camera_fps', cameraFps),
      if (lidar != null) _prefs.setBool('map', lidar),
      if (mainView != null) _prefs.setString('main_view', mainView),
      if (deadman != null) _prefs.setBool('deadman', deadman),
      if (showLoad != null) _prefs.setBool('show_load', showLoad),
      if (showTrip != null) _prefs.setBool('show_trip', showTrip),
      if (showWarnings != null) _prefs.setBool('show_warnings', showWarnings),
      if (stopDwell != null) _prefs.setDouble('dwell', stopDwell),
      if (gear != null) _prefs.setInt('gear', _gear(gear)),
      if (skydroidChannels != null && skydroidChannels.length == 3)
        _prefs.setString('h12_channels', skydroidChannels.join(',')),
      if (skydroidInvert != null && skydroidInvert.length == 3)
        _prefs.setString('h12_invert', skydroidInvert.map((b) => b ? '1' : '0').join()),
      if (vendor != null)
        vendor.isEmpty || vendor == Brand.defaultVendor
            ? _prefs.remove('vendor_name')
            : _prefs.setString('vendor_name', vendor),
      if (vendorLogo != null)
        vendorLogo.isEmpty
            ? _prefs.remove('vendor_logo')
            : _prefs.setString('vendor_logo', vendorLogo),
    ];
    // the cache holds the new values already: apply them now, the disk catches up
    notifyListeners();
    await Future.wait(writes);
  }
}
