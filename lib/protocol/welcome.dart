import 'commands.dart';
import 'json_fields.dart';

/// WebRTC video the robot offers (MediaMTX, WHEP): `http://<robot>:<port>/<path>/whep`.
class VideoOffer {
  const VideoOffer(this.port, this.path);

  /// Null unless `welcome.video` names a valid port and path.
  static VideoOffer? fromJson(Object? json) {
    if (json is! Map) return null;
    final port = json['port'];
    final path = json['path'];
    if (port is! int || port <= 0 || port > 65535) return null;
    if (path is! String || !RegExp(r'^[A-Za-z0-9_.~-]+(/[A-Za-z0-9_.~-]+)*$').hasMatch(path)) {
      return null;
    }
    if (path.split('/').any((segment) => segment == '.' || segment == '..')) return null;
    return VideoOffer(port, path);
  }

  final int port;
  final String path;

  /// The WHEP endpoint on the robot at [host] (the address the teleop link uses).
  Uri whep(String host) =>
      Uri(scheme: 'http', host: host, port: port, pathSegments: [...path.split('/'), 'whep']);
}

/// The robot's answer to `hello`.
class Welcome {
  const Welcome({
    required this.name,
    required this.commands,
    required this.robotCommands,
    required this.limits,
    this.video,
    this.robot = '',
    this.cameras = const [],
    this.serial = '',
    this.version = '',
  });

  factory Welcome.fromJson(Map<String, dynamic> json) {
    final commands = asStrings(json['commands']);
    final robot = json.containsKey('robot_commands')
        ? asStrings(json['robot_commands'])
        : commands.where((c) => !stackCommands.contains(c)).toList();
    final raw = json['limits'];
    final limits = raw is List && raw.length == 3 && raw.every((v) => asNum(v) != null)
        ? raw.map((v) => asNum(v)!).toList()
        : const [0.5, 0.3, 1.0];
    return Welcome(
      name: asStr(json['name']),
      commands: commands,
      robotCommands: robot,
      limits: limits,
      video: VideoOffer.fromJson(json['video']),
      robot: asStr(json['robot']),
      cameras: asStrings(json['cameras']),
      serial: asStr(json['serial']),
      version: asStr(json['version']),
    );
  }

  final String name;
  final List<String> commands;

  /// The robot driver's commands (std_srvs/Trigger), in the order the robot lists them.
  final List<String> robotCommands;

  /// Speed maxima [vx m/s, vy m/s, wz rad/s].
  final List<double> limits;

  /// WebRTC video, when the robot runs MediaMTX; else the camera comes as JPEG frames only.
  final VideoOffer? video;

  /// The robot's kind ('x30'); empty for the Dharma stack.
  final String robot;

  /// The cameras the robot streams as JPEG frames (X30: visible, thermal), the first by default.
  final List<String> cameras;

  /// The robot's serial number and its software's version, when it says.
  final String serial;
  final String version;

  bool has(String command) => commands.contains(command);
}
