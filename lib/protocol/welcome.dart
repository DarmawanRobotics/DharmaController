import 'commands.dart';
import 'json_fields.dart';
import 'layers.dart' show Layers;

/// Where and how to ask the robot's MediaMTX for one camera over WHEP.
class WhepTarget {
  const WhepTarget(this.endpoint, this.user, this.token);

  final Uri endpoint;

  /// HTTP Basic credentials: the robot's own video ones, else none at all (both empty) when its
  /// MediaMTX needs none, else `teleop` and the teleop token.
  final String user;
  final String token;
}

/// WebRTC video the robot offers (MediaMTX, WHEP): `http://<robot>:<port>/<path>/whep`.
///
/// Optionally its own [host], a path per camera ([paths]) and its own credentials ([user],
/// [token]), apart from the teleop password, or that it needs no credentials at all ([open]).
class VideoOffer {
  const VideoOffer(
    this.port,
    this.path, {
    this.host,
    this.paths = const {},
    this.user = '',
    this.token = '',
    this.open = false,
  });

  /// The user of the teleop token on the robot's MediaMTX.
  static const teleopUser = 'teleop';

  static final _path = RegExp(r'^[A-Za-z0-9_.~-]+(/[A-Za-z0-9_.~-]+)*$');
  static final _label = RegExp(r'^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$');

  /// Null unless `welcome.video` names a valid port and path. A broken host, camera path or
  /// credential is left out; the offer stays. Only `"auth": "none"` makes it [open].
  static VideoOffer? fromJson(Object? json) {
    if (json is! Map) return null;
    final port = json['port'];
    final path = validPath(json['path']);
    if (port is! int || port <= 0 || port > 65535 || path == null) return null;
    final raw = json['paths'];
    final paths = <String, String>{};
    if (raw is Map) {
      for (final MapEntry(:key, :value) in raw.entries) {
        final valid = validPath(value);
        if (key is String && key.isNotEmpty && valid != null) paths[key] = valid;
      }
    }
    final user = asStr(json['user']);
    return VideoOffer(
      port,
      path,
      host: validHost(json['host']),
      paths: Map.unmodifiable(paths),
      // a Basic auth user cannot hold a colon
      user: user.contains(':') ? '' : user,
      token: asStr(json['token']),
      open: json['auth'] == 'none',
    );
  }

  /// [value] when it is a MediaMTX path (`camera`, `robot/front`), else null.
  static String? validPath(Object? value) {
    if (value is! String || !_path.hasMatch(value)) return null;
    if (value.split('/').any((segment) => segment == '.' || segment == '..')) return null;
    return value;
  }

  /// [value] when it is an IPv4 address or a host name alone (no scheme, port or path), else
  /// null.
  static String? validHost(Object? value) {
    if (value is! String || value.isEmpty || value.length > 253) return null;
    final labels = value.split('.');
    if (!labels.every(_label.hasMatch)) return null;
    if (RegExp(r'^[0-9.]+$').hasMatch(value)) {
      // digits only: an IPv4 address, nothing else
      final ok = labels.length == 4 && labels.every((l) => l.length <= 3 && int.parse(l) <= 255);
      if (!ok) return null;
    }
    return value;
  }

  final int port;

  /// The default camera's path.
  final String path;

  /// The robot's video address, when it is not the one the teleop link uses.
  final String? host;

  /// The MediaMTX path of each camera, by camera id.
  final Map<String, String> paths;

  /// The robot's own video credentials; empty when the teleop token serves or none is needed.
  final String user;
  final String token;

  /// The robot's MediaMTX lets anyone read the video (`"auth": "none"`): the WHEP request needs
  /// no credentials.
  final bool open;

  /// The robot names video credentials of its own.
  bool get ownCredentials => user.isNotEmpty && token.isNotEmpty;

  /// The WHEP endpoint of [path] (the default camera's when null), on [host] or else the robot
  /// at [teleopHost] (the address the teleop link uses).
  Uri whep(String teleopHost, {String? path}) => Uri(
    scheme: 'http',
    host: host ?? teleopHost,
    port: port,
    pathSegments: [...(path ?? this.path).split('/'), 'whep'],
  );

  /// The path of [camera], or null when that camera comes as JPEG frames only: its own path,
  /// else the default path for the default camera ([isDefault]).
  String? pathFor(String camera, {required bool isDefault}) =>
      paths[camera] ?? (isDefault ? path : null);

  /// WebRTC may play in a session of [protocol]. A sealed session (2) keeps the teleop password
  /// inside it, so the WHEP request may carry only the robot's own video credentials, or none
  /// when its MediaMTX needs none ([open]).
  bool allowedIn(int protocol) => protocol != 2 || ownCredentials || open;

  /// The WHEP request for [camera], or null when it comes as JPEG frames (no path, or a sealed
  /// session with neither video credentials of its own nor [open]). Own credentials come first;
  /// an [open] offer gets none at all (empty user and token), in any session.
  WhepTarget? target({
    required String camera,
    required bool isDefault,
    required String teleopHost,
    required String teleopToken,
    required int protocol,
  }) {
    final path = pathFor(camera, isDefault: isDefault);
    if (path == null || !allowedIn(protocol)) return null;
    final endpoint = whep(teleopHost, path: path);
    if (ownCredentials) return WhepTarget(endpoint, user, token);
    // MediaMTX needs none: sending the teleop token anyway would only expose it
    if (open) return WhepTarget(endpoint, '', '');
    return WhepTarget(endpoint, teleopUser, teleopToken);
  }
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
    this.layers,
    this.controllers = const [],
    this.controller = '',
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
      layers: json.containsKey('layers') ? asStrings(json['layers']) : null,
      controllers: asStrings(json['controllers']),
      controller: asStr(json['controller']),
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

  /// The layers the robot has for the map (`lidar`, `map`, `field`: [Layers]); null from a robot
  /// that names none (an older bridge), which shows the live scan as before and no other layer.
  final List<String>? layers;

  /// The path controllers the robot offers (`holonomic`, `neupan`), in its order; empty from a
  /// robot that offers no choice (neupan.dart).
  final List<String> controllers;

  /// The path controller that drove the routes when the session opened; empty when the robot
  /// does not say.
  final String controller;

  bool has(String command) => commands.contains(command);
}
