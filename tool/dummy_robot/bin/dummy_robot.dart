// A pretend robot that speaks the teleop protocol v1 (Pashupati's teleop_udp_node), so the app
// can be tried on a laptop, an emulator or a phone without a robot:
//
//   cd tool/dummy_robot && dart pub get && dart run bin/dummy_robot.dart --robot lite3
//
// It walks around a simulated hall: drive it in REMOTE, record a route, start a patrol in AUTO.
// It answers discovery (its card lights up on the app's start screen), sends telemetry at 10 Hz,
// a 3D-ish lidar scan at 10 Hz, camera JPEGs at the rate the app asks, and the loaded route.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const usage = '''
Pretend robot for the Pashupati controller app.

  dart run bin/dummy_robot.dart [--robot l1w|go2|lite3|s10] [--port 9870] [--token TOKEN]
                                [--name NAME] [--no-camera]

--robot    the model it claims to be (its card on the app's start screen lights up)
--token    the token the app must send; empty (default) takes any token
--port     UDP port (the app's port, 9870 by default)

On this Mac the app finds it by itself (it probes 127.0.0.1). From an Android emulator set the
robot's address to 10.0.2.2 in the admin settings; from a phone on the same Wi-Fi use this Mac's
address (it is printed below).
''';

const models = {
  'l1w': (
    'genisom-l1w-dummy',
    [
      'stand_up', 'sit_down', 'balance_stand_mode', 'move_mode', 'lock_mode', 'slow_speed', //
      'normal_speed', 'fast_speed', 'emergency_stop',
    ],
    [1.2, 0.5, 1.5],
  ),
  'go2': (
    'unitree-go2-dummy',
    ['stand_up', 'sit_down', 'recovery_stand', 'balance_stand', 'hello', 'stretch', 'dance', 'damp'],
    [1.0, 0.5, 1.5],
  ),
  'lite3': (
    'deep-lite3-dummy',
    [
      'stand_up', 'sit_down', 'balance_stand_mode', 'move_mode', 'slow_speed', 'normal_speed', //
      'fast_speed', 'emergency_stop',
    ],
    [1.0, 0.4, 1.2],
  ),
  's10': (
    'lynx-s10-dummy',
    ['stand_up', 'sit_down', 'gait_walk', 'gait_off_road', 'gait_stair', 'height_normal', 'height_crawl'],
    [2.0, 0.5, 1.8],
  ),
};

const pashupatiCommands = [
  'set_mode', 'estop', 'estop_release', 'nav_start', 'nav_stop', 'nav_pause', 'nav_resume', //
  'record_start', 'record_stop', 'mark_stop', 'load_route', 'get_route', 'list_routes', //
  'localize', 'record_tags', 'inspection_set', 'inspection_models', 'inspection_categories', //
  'people_set', 'nav_speed', 'trip_reset',
];

Future<void> main(List<String> args) async {
  String option(String name, String fallback) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  if (args.contains('-h') || args.contains('--help')) {
    stdout.write(usage);
    return;
  }
  final kind = option('robot', 'lite3');
  if (!models.containsKey(kind)) {
    stderr.writeln('unknown --robot $kind (${models.keys.join(', ')})');
    exitCode = 64;
    return;
  }
  final robot = DummyRobot(
    kind: kind,
    port: int.parse(option('port', '9870')),
    token: option('token', ''),
    name: option('name', models[kind]!.$1),
    camera: !args.contains('--no-camera'),
  );
  await robot.start();
}

// ------------------------------------------------------------------ the world

/// A wall or a box side: from (x0, y0) to (x1, y1), [height] metres tall.
class Wall {
  const Wall(this.x0, this.y0, this.x1, this.y1, this.height);
  final double x0, y0, x1, y1, height;
}

/// A hall of 24 x 16 m with pillars, shelves, crates and a low barrier, all in map metres.
final List<Wall> world = () {
  final walls = <Wall>[];
  void box(double cx, double cy, double w, double d, double h) {
    final x0 = cx - w / 2, x1 = cx + w / 2, y0 = cy - d / 2, y1 = cy + d / 2;
    walls
      ..add(Wall(x0, y0, x1, y0, h))
      ..add(Wall(x1, y0, x1, y1, h))
      ..add(Wall(x1, y1, x0, y1, h))
      ..add(Wall(x0, y1, x0, y0, h));
  }

  void pillar(double cx, double cy, double r) {
    const n = 10;
    for (var i = 0; i < n; i++) {
      final a = 2 * math.pi * i / n, b = 2 * math.pi * (i + 1) / n;
      walls.add(
        Wall(cx + r * math.cos(a), cy + r * math.sin(a), cx + r * math.cos(b), cy + r * math.sin(b), 3),
      );
    }
  }

  // outer walls, with a doorway on the east side
  walls
    ..add(const Wall(-4, -4, 20, -4, 3))
    ..add(const Wall(20, -4, 20, 4, 3))
    ..add(const Wall(20, 6, 20, 12, 3))
    ..add(const Wall(20, 12, -4, 12, 3))
    ..add(const Wall(-4, 12, -4, -4, 3));
  for (final x in [2.0, 8.0, 14.0]) {
    pillar(x, 4, 0.35);
  }
  box(5, 9.5, 4, 0.6, 1.8); // shelf
  box(11, 9.5, 4, 0.6, 1.8);
  box(16.5, -1.5, 1.2, 1.2, 0.7); // crates
  box(17.8, -1.8, 0.8, 0.8, 0.45);
  box(-1.5, 8, 1.0, 2.5, 1.1); // cabinet
  walls.add(const Wall(6, 1, 10, 1, 0.35)); // a low barrier only the low beams see
  return walls;
}();

/// Distance along the ray from (x, y) at [angle] to the nearest wall taller than [z], or null.
double? cast(double x, double y, double angle, double z) {
  final dx = math.cos(angle), dy = math.sin(angle);
  double? best;
  for (final w in world) {
    if (w.height < z) continue;
    final ex = w.x1 - w.x0, ey = w.y1 - w.y0;
    final denom = dx * ey - dy * ex;
    if (denom.abs() < 1e-9) continue;
    final t = ((w.x0 - x) * ey - (w.y0 - y) * ex) / denom;
    final u = ((w.x0 - x) * dy - (w.y0 - y) * dx) / denom;
    if (t > 0.05 && u >= 0 && u <= 1 && (best == null || t < best)) best = t;
  }
  return best;
}

/// The patrol loop around the hall, a point every 0.3 m, three stop points.
List<List<double>> defaultRoute() {
  final points = <List<double>>[];
  void line(double x0, double y0, double x1, double y1) {
    final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) / 0.3).round();
    for (var i = 0; i < n; i++) {
      points.add([x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 0.0]);
    }
  }

  line(0, 0, 17, 0);
  line(17, 0, 17, 7);
  line(17, 7, 0, 7);
  line(0, 7, 0, 0);
  points.add([0.0, 0.0, 0.0]);
  points[30][2] = 8; // stop points with their inspection seconds
  points[60][2] = 5;
  points[100][2] = 8;
  return points;
}

// ------------------------------------------------------------------ the robot

class Session {
  Session(this.address, this.port, this.name);
  final InternetAddress address;
  final int port;
  final String name;
  DateTime heard = DateTime.now();
  bool camera = true, lidar = true, video = false;
  double cameraFps = 12;
  final results = <int, Map<String, Object?>>{}; // command id -> its ack (the app resends)
}

class DummyRobot {
  DummyRobot({
    required this.kind,
    required this.port,
    required this.token,
    required this.name,
    required this.camera,
  });

  final String kind;
  final int port;
  final String token;
  final String name;
  final bool camera;

  late final RawDatagramSocket socket;
  final rng = math.Random(7);
  Session? session;

  // state
  double x = 0, y = 0, yaw = 0;
  double vx = 0, vy = 0, wz = 0; // what the robot does now
  double jx = 0, jy = 0, jz = 0; // the joystick
  DateTime joyAt = DateTime.fromMillisecondsSinceEpoch(0);
  String mode = 'auto';
  bool estop = false;
  String nav = 'NAV_INACTIVE';
  String navMessage = '';
  int lap = 0;
  int target = 0;
  double dwellLeft = 0;
  double patrolSpeed = 0.6;
  bool recording = false;
  final recorded = <List<double>>[];
  List<List<double>> route = defaultRoute();
  String localization = 'apriltag "base_map" (auto start)';
  double battery = 87;
  double tripM = 0, tripS = 0, tripTop = 0;
  DateTime tripSince = DateTime.now();
  bool inspectionOn = true;
  double inspectionInterval = 2;
  String model = 'qwen3-vl:2b-instruct';
  int inspections = 0, reports = 0;
  String lastFinding = 'none';
  DateTime lastInspection = DateTime.now();
  bool peopleOn = true;
  int seq = 0;
  int frame = 0;
  final categories = <Map<String, Object?>>[
    {'name': 'trash', 'desc': 'any loose item lying on the floor', 'report': true, 'builtin': true},
    {'name': 'spill', 'desc': 'liquid, a wet patch or a puddle', 'report': true, 'builtin': true},
    {'name': 'stain', 'desc': 'a dry dirty mark or smear', 'report': false, 'builtin': true},
  ];

  (String, List<String>, List<double>) get spec => models[kind]!;

  Future<void> start() async {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    socket.broadcastEnabled = true;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = socket.receive()) != null) {
        _onDatagram(d!);
      }
    });
    final addresses = [
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in i.addresses) '${i.name} ${a.address}',
    ];
    stdout
      ..writeln('Dummy $kind "$name" on UDP $port${token.isEmpty ? ' (any token)' : ' (token set)'}')
      ..writeln('  this computer: 127.0.0.1, ${addresses.join(', ')}')
      ..writeln('  Ctrl-C to stop.');

    var last = DateTime.now();
    Timer.periodic(const Duration(milliseconds: 20), (_) {
      final now = DateTime.now();
      _step(now.difference(last).inMicroseconds / 1e6, now);
      last = now;
    });
    Timer.periodic(const Duration(milliseconds: 100), (_) => _tick10());
    _cameraLoop();
    ProcessSignal.sigint.watch().listen((_) {
      stdout.writeln('\nbye');
      exit(0);
    });
  }

  // ---------------------------------------------------------------- network

  void _send(Map<String, Object?> message, InternetAddress address, int port) {
    socket.send(utf8.encode(jsonEncode(message)), address, port);
  }

  void _toApp(Map<String, Object?> message) {
    final s = session;
    if (s != null) _send(message, s.address, s.port);
  }

  void _onDatagram(Datagram d) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(d.data));
    } on FormatException {
      return;
    }
    if (json is! Map<String, dynamic>) return;
    final type = json['t'];
    if (type == 'discover') {
      _send({
        't': 'beacon',
        'name': name,
        'secured': token.isNotEmpty,
        'in_use_by': session?.name ?? '',
        'mode': mode,
        'battery': battery.roundToDouble(),
        'robot': kind,
      }, d.address, d.port);
      return;
    }
    if (token.isNotEmpty && json['k'] != token) {
      _send({'t': 'denied'}, d.address, d.port);
      return;
    }
    final s = session;
    final same = s != null && s.address.address == d.address.address && s.port == d.port;
    if (type == 'hello') {
      if (s != null && !same && DateTime.now().difference(s.heard).inSeconds < 3) {
        _send({'t': 'busy', 'msg': s.name}, d.address, d.port);
        return;
      }
      final fresh = !same;
      final next = same ? s : Session(d.address, d.port, '${json['name'] ?? 'handheld'}');
      session = next;
      next.heard = DateTime.now();
      _streams(next, json['streams']);
      _send(_welcome(), d.address, d.port);
      if (fresh) {
        stdout.writeln('${next.name} connected from ${d.address.address}');
        _sendRoute();
      }
      return;
    }
    if (!same) return;
    s.heard = DateTime.now();
    switch (type) {
      case 'joy':
        jx = _num(json['vx']);
        jy = _num(json['vy']);
        jz = _num(json['wz']);
        joyAt = DateTime.now();
      case 'ping':
        _toApp({'t': 'pong', 'ts': json['ts']});
      case 'streams':
        _streams(s, json);
      case 'cmd':
        _onCommand(s, json);
      case 'bye':
        stdout.writeln('${s.name} left');
        session = null;
        jx = jy = jz = 0;
    }
  }

  static double _num(Object? v) => v is num && v.isFinite ? v.toDouble() : 0;

  void _streams(Session s, Object? json) {
    if (json is! Map) return;
    s.camera = json['camera'] != false;
    s.lidar = json['lidar'] != false;
    s.video = json['video'] == true;
    final fps = json['camera_fps'];
    if (fps is num && fps > 0) s.cameraFps = fps.toDouble().clamp(1, 30);
  }

  Map<String, Object?> _welcome() => {
    't': 'welcome',
    'name': name,
    'robot': kind,
    'commands': [...pashupatiCommands, ...spec.$2],
    'robot_commands': spec.$2,
    'limits': spec.$3,
  };

  // ---------------------------------------------------------------- commands

  void _onCommand(Session s, Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return;
    final done = s.results[id];
    if (done != null) {
      _toApp(done);
      return;
    }
    final name = '${json['name']}';
    final args = json['args'] is Map ? json['args'] as Map : const {};
    void answer(bool ok, [String msg = '', Object? data]) {
      final ack = {'t': 'ack', 'id': id, 'ok': ok, 'msg': msg, if (data != null) 'data': data};
      s.results[id] = ack;
      if (s.results.length > 200) s.results.remove(s.results.keys.first);
      _toApp(ack);
    }

    stdout.writeln('cmd $name ${args.isEmpty ? '' : jsonEncode(args)}');
    switch (name) {
      case 'set_mode':
        final m = '${args['mode']}';
        if (m != 'auto' && m != 'remote') return answer(false, 'unknown mode');
        mode = m;
        answer(true);
      case 'estop':
        estop = true;
        if (nav != 'NAV_INACTIVE') nav = 'PAUSED';
        answer(true);
      case 'estop_release':
        estop = false;
        answer(true);
      case 'nav_start':
        if (route.length < 2) return answer(false, 'no route loaded');
        nav = 'JOINING';
        target = _nearest();
        answer(true);
      case 'nav_pause':
        nav = 'PAUSED';
        answer(true);
      case 'nav_resume':
        nav = 'FOLLOWING';
        answer(true);
      case 'nav_stop':
        nav = 'NAV_INACTIVE';
        navMessage = '';
        answer(true);
      case 'nav_speed':
        patrolSpeed = _num(args['speed']).clamp(0.2, 1.2);
        answer(true);
      case 'record_start':
        recording = true;
        recorded
          ..clear()
          ..add([x, y, 0.0]);
        answer(true);
      case 'mark_stop':
        if (!recording) return answer(false, 'not recording');
        recorded.add([x, y, _num(args['dwell'])]);
        answer(true);
      case 'record_stop':
        recording = false;
        if (recorded.length > 1) {
          route = List.of(recorded);
          _sendRoute();
        }
        answer(true, 'saved ${recorded.length} points');
      case 'list_routes':
        answer(true, '', ['/home/robot/routes/hall_loop.csv', '/home/robot/routes/recorded.csv']);
      case 'load_route':
        route = '${args['file']}'.contains('recorded') && recorded.length > 1
            ? List.of(recorded)
            : defaultRoute();
        _sendRoute();
        answer(true);
      case 'get_route':
        _sendRoute();
        answer(true);
      case 'localize':
        _later(s, id, 1200, () {
          localization = 'apriltag "base_map" (manual)';
          return true;
        });
      case 'record_tags':
        _later(s, id, 1500, () => true);
      case 'trip_reset':
        tripM = tripS = tripTop = 0;
        tripSince = DateTime.now();
        answer(true);
      case 'inspection_set':
        if (args.containsKey('enabled')) inspectionOn = args['enabled'] == true;
        if (args.containsKey('interval')) inspectionInterval = _num(args['interval']);
        if (args['model'] is String) model = args['model'] as String;
        if (args['categories'] is List) {
          categories
            ..clear()
            ..addAll((args['categories'] as List).whereType<Map>().map((m) => {...m, 'builtin': false}));
        }
        answer(true);
      case 'inspection_models':
        answer(true, '', [
          {'name': 'qwen3-vl:2b-instruct', 'installed': true, 'active': model == 'qwen3-vl:2b-instruct'},
          {'name': 'moondream:latest', 'installed': true, 'active': model == 'moondream:latest'},
        ]);
      case 'inspection_categories':
        answer(true, '', categories);
      case 'people_set':
        peopleOn = args['enabled'] == true;
        answer(true);
      default:
        if (spec.$2.contains(name)) {
          _later(s, id, 900, () => true); // the robot's own actions take a moment
        } else {
          answer(false, 'unknown command');
        }
    }
  }

  /// A slow command: "running" at once, its result after [ms].
  void _later(Session s, int id, int ms, bool Function() run) {
    _toApp({'t': 'ack', 'id': id, 'ok': null});
    Timer(Duration(milliseconds: ms), () {
      final ok = run();
      final ack = {'t': 'ack', 'id': id, 'ok': ok, 'msg': ''};
      s.results[id] = ack;
      _toApp(ack);
    });
  }

  int _nearest() {
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < route.length; i++) {
      final d = math.pow(route[i][0] - x, 2) + math.pow(route[i][1] - y, 2).toDouble();
      if (d < bestD) {
        bestD = d.toDouble();
        best = i;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------- motion

  void _step(double dt, DateTime now) {
    double cx = 0, cy = 0, cz = 0;
    if (estop) {
      // held still
    } else if (mode == 'remote') {
      if (now.difference(joyAt).inMilliseconds < 500) {
        cx = jx;
        cy = jy;
        cz = jz;
      }
    } else if (const {'JOINING', 'FOLLOWING', 'APPROACHING'}.contains(nav)) {
      (cx, cy, cz) = _follow(dt);
    } else if (nav == 'DWELLING') {
      dwellLeft -= dt;
      navMessage = 'inspecting ${dwellLeft.ceil()} s';
      if (dwellLeft <= 0) {
        nav = 'FOLLOWING';
        navMessage = 'lap $lap';
        target = (target + 1) % route.length;
      }
    }
    // a little inertia, as a real robot has
    final k = math.min(1.0, dt * 8);
    vx += (cx - vx) * k;
    vy += (cy - vy) * k;
    wz += (cz - wz) * k;
    // walls stop it
    final nx = x + (vx * math.cos(yaw) - vy * math.sin(yaw)) * dt;
    final ny = y + (vx * math.sin(yaw) + vy * math.cos(yaw)) * dt;
    final heading = math.atan2(ny - y, nx - x);
    final step = math.sqrt(math.pow(nx - x, 2) + math.pow(ny - y, 2));
    final free = step == 0 ? null : cast(x, y, heading, 0.2);
    if (step > 0 && free != null && free < 0.35 + step) {
      vx = vy = 0;
    } else {
      x = nx;
      y = ny;
      tripM += step;
      if (step > 0.001) tripS += dt;
    }
    yaw = math.atan2(math.sin(yaw + wz * dt), math.cos(yaw + wz * dt));
    final speed = dt > 0 ? step / dt : 0.0;
    if (speed > tripTop) tripTop = speed;
    battery = math.max(5, battery - dt * (0.002 + speed * 0.01));
    if (recording && recorded.isNotEmpty) {
      final last = recorded.last;
      if (math.sqrt(math.pow(last[0] - x, 2) + math.pow(last[1] - y, 2)) > 0.3) {
        recorded.add([x, y, 0.0]);
      }
    }
  }

  /// Pure pursuit along the route; stops at the stop points.
  (double, double, double) _follow(double dt) {
    if (route.length < 2) return (0, 0, 0);
    var goal = route[target];
    var dist = math.sqrt(math.pow(goal[0] - x, 2) + math.pow(goal[1] - y, 2));
    while (dist < 0.4) {
      if (goal[2] > 0 && nav != 'JOINING') {
        nav = 'DWELLING';
        dwellLeft = goal[2];
        return (0, 0, 0);
      }
      target++;
      if (target >= route.length) {
        target = 0;
        lap++;
      }
      if (nav == 'JOINING') nav = 'FOLLOWING';
      navMessage = 'lap $lap';
      goal = route[target];
      dist = math.sqrt(math.pow(goal[0] - x, 2) + math.pow(goal[1] - y, 2));
    }
    final next = route.skip(target).take(12).firstWhere((p) => p[2] > 0, orElse: () => const []);
    if (next.isNotEmpty && nav == 'FOLLOWING') nav = 'APPROACHING';
    if (next.isEmpty && nav == 'APPROACHING') nav = 'FOLLOWING';
    final bearing = math.atan2(goal[1] - y, goal[0] - x);
    final err = math.atan2(math.sin(bearing - yaw), math.cos(bearing - yaw));
    final turn = (err * 2.2).clamp(-1.2, 1.2);
    final ahead = patrolSpeed * math.max(0, math.cos(err));
    return (ahead, 0.0, turn);
  }

  // ---------------------------------------------------------------- telemetry and streams

  void _tick10() {
    final s = session;
    if (s == null) return;
    if (DateTime.now().difference(s.heard).inSeconds > 3) {
      stdout.writeln('${s.name} went silent');
      session = null;
      jx = jy = jz = 0;
      return;
    }
    _toApp(_state());
    if (s.lidar) _sendStream(2, _scan());
    _inspect();
  }

  Map<String, Object?> _state() {
    final now = DateTime.now();
    final speed = math.sqrt(vx * vx + vy * vy);
    final near = cast(x, y, yaw, 0.2) ?? 99;
    final people = peopleOn && (now.second ~/ 10).isEven ? 1 + (now.second % 3) : 0;
    return {
      't': 'state',
      'seq': ++seq,
      'pose': [x, y, yaw],
      'mode': mode,
      'nav': nav,
      'nav_msg': navMessage,
      'mission': nav == 'NAV_INACTIVE' ? '' : 'hall_loop',
      'localization': localization,
      'recording': recording,
      'battery': {'pct': battery, 'v': 44 + battery / 25, 'a': -2.5 - speed * 6, 'temp': 34.5},
      'driver': {'level': 0, 'msg': ''},
      'cmd': [vx, vy, wz],
      'health': {
        'ok': battery > 15,
        'issues': battery > 15 ? <String>[] : ['battery low'],
        'cpu': 28 + 10 * math.sin(now.millisecondsSinceEpoch / 4000),
        'gpu': 35 + (inspectionOn ? 20 : 0) + 8 * math.sin(now.millisecondsSinceEpoch / 2500),
        'ram': 47,
        'ram_used': 7.3,
        'ram_total': 15.3,
        'temp': 52 + 4 * math.sin(now.millisecondsSinceEpoch / 9000),
      },
      'estop': estop,
      'field': near < 0.6 ? 'stop' : (near < 1.2 ? 'limited' : 'clear'),
      'tags': (now.second % 20) < 6
          ? [
              [3, 0.42, 0.36, 0.55, 0.37, 0.55, 0.55, 0.42, 0.54],
            ]
          : const [],
      'inspection': {
        'on': inspectionOn,
        'state': inspectionOn ? 'running' : 'off',
        'model': model,
        'interval': inspectionInterval,
        'count': inspections,
        'reports': reports,
        'queue': inspectionInterval > 0 ? inspections % 4 : 0,
        'queue_max': 8,
        'last': {
          'cat': lastFinding,
          'reported': lastFinding != 'none',
          'ms': 820,
          'age': now.difference(lastInspection).inSeconds,
          'desc': lastFinding == 'none' ? 'clean floor' : 'a $lastFinding near the shelf',
          'source': 'periodic',
        },
      },
      'people': {
        'on': peopleOn,
        'state': peopleOn ? 'running' : 'off',
        'count': people,
        'ms': 45,
        'age': 0,
        'backend': 'dummy',
        'boxes': [
          for (var i = 0; i < people; i++)
            [0.12 + i * 0.25, 0.3, 0.24 + i * 0.25, 0.9, 0.8 + i * 0.05],
        ],
      },
      'speed': {'target': patrolSpeed, 'min': 0.2, 'max': 1.2},
      'trip': {
        'm': tripM,
        's': tripS,
        'v': speed,
        'avg': tripS > 0 ? tripM / tripS : 0,
        'max': tripTop,
        'since': tripSince.millisecondsSinceEpoch / 1000,
      },
      'net': {'online': true, 'ms': 38 + rng.nextInt(25), 'loss': 0, 'target': '1.1.1.1'},
    };
  }

  void _inspect() {
    if (!inspectionOn) return;
    final every = inspectionInterval <= 0 ? 1.5 : inspectionInterval;
    if (DateTime.now().difference(lastInspection).inMilliseconds < every * 1000) return;
    lastInspection = DateTime.now();
    inspections++;
    final roll = rng.nextDouble();
    lastFinding = roll < 0.08 ? 'trash' : (roll < 0.12 ? 'spill' : 'none');
    if (lastFinding != 'none') reports++;
  }

  /// Rays every 0.5 degrees at five heights, as int16 cm (x, y, z) in the robot frame.
  Uint8List _scan() {
    const layers = [-0.12, 0.15, 0.45, 0.9, 1.35];
    const rays = 720;
    final out = BytesBuilder(copy: false);
    final data = ByteData(rays * layers.length * 6);
    var n = 0;
    for (final z in layers) {
      for (var i = 0; i < rays; i++) {
        final a = 2 * math.pi * i / rays;
        final r = cast(x, y, yaw + a, z + 0.3);
        if (r == null || r > 30) continue;
        final noisy = r + (rng.nextDouble() - 0.5) * 0.03;
        data
          ..setInt16(n * 6, (noisy * math.cos(a) * 100).round(), Endian.little)
          ..setInt16(n * 6 + 2, (noisy * math.sin(a) * 100).round(), Endian.little)
          ..setInt16(n * 6 + 4, (z * 100).round(), Endian.little);
        n++;
      }
    }
    out.add(Uint8List.view(data.buffer, 0, n * 6));
    return out.takeBytes();
  }

  void _sendRoute() {
    _sendStream(3, Uint8List.fromList(utf8.encode(jsonEncode({'t': 'route', 'points': route}))));
  }

  /// `PSH1`, u8 stream, u32 frame, u16 chunk, u16 count, then up to 1200 bytes of payload.
  void _sendStream(int stream, Uint8List payload) {
    final s = session;
    if (s == null) return;
    const chunk = 1200;
    final count = math.max(1, (payload.length / chunk).ceil());
    frame = (frame + 1) & 0xFFFFFFFF;
    for (var i = 0; i < count; i++) {
      final part = payload.sublist(i * chunk, math.min(payload.length, (i + 1) * chunk));
      final header = ByteData(13)
        ..setUint8(0, 0x50)
        ..setUint8(1, 0x53)
        ..setUint8(2, 0x48)
        ..setUint8(3, 0x31)
        ..setUint8(4, stream)
        ..setUint32(5, frame, Endian.little)
        ..setUint16(9, i, Endian.little)
        ..setUint16(11, count, Endian.little);
      socket.send([...header.buffer.asUint8List(), ...part], s.address, s.port);
    }
  }

  /// A first-person view of the hall: sky, floor tiles that move and turn with the robot,
  /// the walls as columns (a tiny raycaster), and a text line.
  Future<void> _cameraLoop() async {
    if (!camera) return;
    const w = 320, h = 180;
    final image = img.Image(width: w, height: h);
    while (true) {
      final s = session;
      final fps = s?.cameraFps ?? 5;
      await Future<void>.delayed(Duration(milliseconds: (1000 / fps).round()));
      if (s == null || !s.camera || s.video) continue;
      const fov = 1.4;
      for (var px = 0; px < w; px++) {
        final a = yaw + fov / 2 - fov * px / w;
        final d = (cast(x, y, a, 1.0) ?? 30) * math.cos(a - yaw);
        final wallH = math.min(h * 1.0, h * 0.9 / math.max(0.3, d));
        final top = (h / 2 - wallH / 2).round(), bottom = (h / 2 + wallH / 2).round();
        final shade = (220 / (1 + d * 0.25)).round();
        for (var py = 0; py < h; py++) {
          if (py < top) {
            final t = py / (h / 2);
            image.setPixelRgb(px, py, (40 + 30 * t).round(), (60 + 40 * t).round(), (90 + 50 * t).round());
          } else if (py <= bottom) {
            image.setPixelRgb(px, py, (shade * 0.75).round(), (shade * 0.8).round(), shade);
          } else {
            // the floor point under this pixel, tiled 1 m
            final row = (py - h / 2) / (h / 2);
            final dist = 0.55 / math.max(0.01, row);
            final fx = x + math.cos(a) * dist, fy = y + math.sin(a) * dist;
            final tile = ((fx.floor() + fy.floor()) & 1) == 0;
            final v = (tile ? 95 : 70) ~/ (1 + dist * 0.15);
            image.setPixelRgb(px, py, v, v + 6, v + 4);
          }
        }
      }
      final stamp = DateTime.now().toIso8601String().substring(11, 19);
      img.drawString(
        image,
        '$name  $stamp  ${mode.toUpperCase()}',
        font: img.arial14,
        x: 6,
        y: 4,
        color: img.ColorRgb8(255, 255, 255),
      );
      _sendStream(1, img.encodeJpg(image, quality: 72));
    }
  }
}
