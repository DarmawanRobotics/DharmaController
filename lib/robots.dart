/// The robots and the handheld controllers this app drives.
///
/// Every robot runs the same receiver (`teleop_udp_node`, teleop protocol v1) with the same
/// token, so only its address differs. The addresses below are the defaults; each can be changed
/// in the admin settings (tap the version three times on the start screen).
library;

import 'package:flutter/material.dart';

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

/// One robot model: what it is called, where it listens, how it looks on the start screen.
class RobotProfile {
  const RobotProfile({
    required this.id,
    required this.name,
    required this.maker,
    required this.host,
    required this.accent,
    this.recommended,
    this.note = '',
  });

  /// Stable key: the settings and the dummy robot (`--robot <id>`) use it.
  final String id;
  final String name;
  final String maker;

  /// Default address of its teleop receiver (port from the settings, 9870).
  final String host;

  /// The card's colour.
  final Color accent;

  /// The controller usually paired with it; null: any of them.
  final Controller? recommended;

  /// What runs on it, shown under the name.
  final String note;

  /// Its picture: drop a PNG (transparent background, ~800 px wide) at this path and rebuild.
  /// Without it the card draws a quadruped silhouette.
  String get image => 'assets/images/robots/$id.png';
}

/// The small robots. The big ones (X30 with a Skydroid G16, M20 with a G20) keep their own app.
const robots = <RobotProfile>[
  RobotProfile(
    id: 'l1w',
    name: 'L1W EDU',
    maker: 'Genisom',
    host: '192.168.234.235',
    accent: Color(0xFF4FD1C5),
    note: 'Pashupati',
  ),
  RobotProfile(
    id: 'go2',
    name: 'Go2 EDU',
    maker: 'Unitree',
    host: '192.168.123.18',
    accent: Color(0xFF7AA2FF),
  ),
  RobotProfile(
    id: 'lite3',
    name: 'Lite3',
    maker: 'Deep Robotics',
    host: '192.168.234.234',
    accent: Color(0xFFFF9F43),
    recommended: Controller.retroid,
    note: 'Pashupati',
  ),
  RobotProfile(
    id: 's10',
    name: 'Lynx S10',
    maker: 'Deep Robotics',
    host: '192.168.1.110',
    accent: Color(0xFFB98CFF),
    recommended: Controller.g12,
  ),
];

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
