/// The robots and the handheld controllers this app drives.
///
/// Every robot runs the same receiver (`teleop_udp_node`, teleop protocol v1) with the same
/// token. What differs (address, cameras, actions) is in assets/robots.json; each address can
/// be changed in the admin settings (tap the version three times on the start screen).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The handheld in the operator's hands; it decides which sticks drive.
enum Controller {
  /// Any Android phone or tablet: the sticks on the touch screen (and the keyboard on a desktop).
  phone,

  /// Retroid Pocket: its own sticks and buttons, as a gamepad.
  retroid,

  /// Skydroid G12: its sticks and keys through Skydroid's RC SDK.
  g12,
}

extension ControllerInfo on Controller {
  String get label => switch (this) {
    Controller.phone => 'HP / Tablet',
    Controller.retroid => 'Retroid Pocket',
    Controller.g12 => 'Skydroid G12',
  };

  /// Short name sent to the robot as the handheld's name.
  String get shortName => switch (this) {
    Controller.phone => 'Phone',
    Controller.retroid => 'Retroid',
    Controller.g12 => 'G12',
  };

  IconData get icon => switch (this) {
    Controller.phone => Icons.smartphone_rounded,
    Controller.retroid => Icons.sports_esports_rounded,
    Controller.g12 => Icons.settings_remote_rounded,
  };
}

/// The handheld this app runs on, from what Android calls it ([model]: manufacturer and model)
/// and what Skydroid's SDK recognizes ([skydroidDevice]: none without the SDK, UNKNOWN on a
/// device it does not know).
Controller detectController({required String model, required String skydroidDevice}) {
  final name = model.toLowerCase();
  if (!const {'', 'none', 'unknown'}.contains(skydroidDevice.toLowerCase())) return Controller.g12;
  if (name.contains('skydroid') || RegExp(r'\b[gh](1[0-9]|20|30)(pro)?\b').hasMatch(name)) {
    return Controller.g12;
  }
  if (name.contains('retroid')) return Controller.retroid;
  return Controller.phone;
}

/// A view the robot streams: what the app asks for (`camera_name`) and what it is called.
class RobotCamera {
  const RobotCamera(
    this.id,
    this.labelId,
    this.labelEn, {
    this.panorama = false,
    this.ptz = false,
    this.depth = false,
    this.thermal = false,
    this.dual = false,
  });

  final String id;
  final String labelId;
  final String labelEn;

  /// A 360 view: drawn wide, whole.
  final bool panorama;

  /// A pan-tilt-zoom camera: its controls show over it.
  final bool ptz;

  /// A depth camera (RealSense).
  final bool depth;

  /// A thermal view.
  final bool thermal;

  /// Two pictures side by side in one frame: the PTZ camera's visible (left) and thermal
  /// (right).
  final bool dual;

  String label(String language) => language == 'id' ? labelId : labelEn;
}

/// A command of the robot's own (stand up, a gait, ...), with its label when the app does not
/// know it already.
class ActionRef {
  const ActionRef(this.name, {this.labelId, this.labelEn, this.confirm});

  final String name;
  final String? labelId;
  final String? labelEn;
  final bool? confirm;
}

/// A titled group of actions behind "More".
class ActionGroup {
  const ActionGroup(this.id, this.items);

  /// gait, posture, tricks, system, other, or a name of its own.
  final String id;
  final List<ActionRef> items;
}

/// One robot model: what it is called, where it listens, its cameras and its actions
/// (assets/robots.json).
class RobotProfile {
  const RobotProfile({
    required this.id,
    required this.name,
    required this.maker,
    required this.host,
    this.recommended,
    this.note = '',
    this.cameras = const [],
    this.basic = const [],
    this.more = const [],
  });

  factory RobotProfile.fromJson(Map<String, dynamic> json) {
    String str(Object? v, [String fallback = '']) => v is String ? v : fallback;
    ActionRef action(Object? v) {
      if (v is Map) {
        return ActionRef(
          str(v['name']),
          labelId: v['id'] is String ? v['id'] as String : null,
          labelEn: v['en'] is String ? v['en'] as String : null,
          confirm: v['confirm'] is bool ? v['confirm'] as bool : null,
        );
      }
      return ActionRef(str(v));
    }

    final actions = json['actions'] is Map ? json['actions'] as Map : const {};
    final controller = str(json['controller']);
    return RobotProfile(
      id: str(json['id']),
      name: str(json['name'], str(json['id'])),
      maker: str(json['maker']),
      host: str(json['host']),
      recommended: Controller.values.where((c) => c.name == controller).firstOrNull,
      note: str(json['note']),
      cameras: [
        if (json['cameras'] is List)
          for (final c in json['cameras'] as List)
            if (c is Map && c['id'] is String)
              RobotCamera(
                c['id'] as String,
                c['label'] is Map
                    ? str((c['label'] as Map)['id'], c['id'] as String)
                    : c['id'] as String,
                c['label'] is Map
                    ? str((c['label'] as Map)['en'], c['id'] as String)
                    : c['id'] as String,
                panorama: c['panorama'] == true,
                ptz: c['ptz'] == true,
                depth: c['depth'] == true,
                thermal: c['thermal'] == true,
                dual: c['dual'] == true,
              ),
      ],
      basic: [
        if (actions['basic'] is List)
          for (final v in actions['basic'] as List) action(v),
      ].where((a) => a.name.isNotEmpty).toList(),
      more: [
        if (actions['more'] is List)
          for (final g in actions['more'] as List)
            if (g is Map && g['items'] is List)
              ActionGroup(str(g['group'], 'other'), [
                for (final v in g['items'] as List) action(v),
              ]),
      ],
    );
  }

  /// Stable key: the settings and the dummy robot (`--robot <id>`) use it.
  final String id;
  final String name;
  final String maker;

  /// Default address of its teleop receiver (port from the settings, 9870).
  final String host;

  /// The controller usually paired with it; null: any of them.
  final Controller? recommended;

  /// What runs on it.
  final String note;

  /// The views it streams, the first by default.
  final List<RobotCamera> cameras;

  /// Its actions on the right rail at once, and the rest behind "More".
  final List<ActionRef> basic;
  final List<ActionGroup> more;

  /// It has a pan-tilt-zoom camera.
  bool get hasPtz => cameras.any((c) => c.ptz);

  /// Its picture: drop a PNG (transparent background, ~800 px wide) at this path and rebuild.
  /// Without it a plain quadruped is drawn.
  String get image => 'assets/images/robots/$id.png';
}

/// The robot models, from assets/robots.json ([loadRobots] at start). The big robots (X30 with
/// a Skydroid G16, M20 with a G20) keep their own app.
List<RobotProfile> robots = const [
  RobotProfile(id: 'robot', name: 'Robot', maker: '', host: '192.168.1.1'),
];

const robotsAsset = 'assets/robots.json';

/// Reads the robot models from [json] (the text of assets/robots.json); keeps the ones there are
/// when it cannot.
void setRobots(String json) {
  try {
    final data = jsonDecode(json);
    final list = data is Map ? data['robots'] : null;
    if (list is! List) return;
    final parsed = [
      for (final entry in list)
        if (entry is Map<String, dynamic>) RobotProfile.fromJson(entry),
    ].where((r) => r.id.isNotEmpty && r.host.isNotEmpty).toList();
    if (parsed.isNotEmpty) robots = parsed;
  } on FormatException {
    // a broken file: the app still starts
  }
}

/// Loads [robotsAsset] from the app's assets.
Future<void> loadRobots([AssetBundle? bundle]) async {
  setRobots(await (bundle ?? rootBundle).loadString(robotsAsset));
}

RobotProfile robotById(String id) =>
    robots.firstWhere((robot) => robot.id == id, orElse: () => robots.first);

/// The robot model a beacon names (`robot` in the beacon or the welcome), or null.
RobotProfile? robotByKind(String kind) {
  final key = kind.toLowerCase();
  for (final robot in robots) {
    if (robot.id == key) return robot;
  }
  return null;
}

/// Shared token of every robot, built in with `--dart-define=TELEOP_TOKEN=...` (kept out of the
/// repository); the admin settings can override it.
const builtInToken = String.fromEnvironment('TELEOP_TOKEN');
