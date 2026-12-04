import 'json_fields.dart';

/// A model name as Ollama lists it: `moondream` -> `moondream:latest` (as the robot compares).
String fullModelName(String model) {
  final name = model.trim();
  return name.split('/').last.contains(':') ? name : '$name:latest';
}

/// Answer to a LAN `discover` probe.
class Beacon {
  const Beacon({
    required this.host,
    required this.name,
    required this.secured,
    required this.inUseBy,
    required this.seen,
    this.mode,
    this.battery,
    this.robot = '',
  });

  factory Beacon.fromJson(Map<String, dynamic> json, String host) => Beacon(
    host: host,
    name: asStr(json['name'], host),
    secured: json['secured'] == true,
    inUseBy: asStr(json['in_use_by']),
    mode: json['mode'] is String ? json['mode'] as String : null,
    battery: asNum(json['battery']),
    robot: asStr(json['robot']),
    seen: DateTime.now(),
  );

  final String host;
  final String name;
  final bool secured;
  final String inUseBy;
  final String? mode;
  final double? battery;

  /// The robot's model (l1w, go2, lite3, s10) when it says; empty otherwise.
  final String robot;
  final DateTime seen;
}
