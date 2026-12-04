import 'dart:convert';

import 'package:flutter/services.dart';

import 'robot_profile.dart';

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
