import 'json_fields.dart';

/// `state.trip`: distance and speeds since the last `trip_reset`, counted on the robot from its
/// LiDAR odometry (dharma_odometry), also while no handheld is connected.
class TripStatus {
  const TripStatus({
    required this.distance,
    required this.movingSeconds,
    required this.speed,
    required this.average,
    required this.top,
    this.since,
  });

  /// Null unless the distance and the speeds are numbers.
  static TripStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final distance = asNum(json['m']);
    final speed = asNum(json['v']);
    if (distance == null || speed == null) return null;
    final since = asNum(json['since']);
    return TripStatus(
      distance: distance,
      movingSeconds: asNum(json['s']) ?? 0,
      speed: speed,
      average: asNum(json['avg']) ?? 0,
      top: asNum(json['max']) ?? 0,
      since: since != null && since > 0
          ? DateTime.fromMillisecondsSinceEpoch((since * 1000).round())
          : null,
    );
  }

  /// m travelled.
  final double distance;

  /// s spent moving.
  final double movingSeconds;

  /// m/s now, average while moving, and the highest.
  final double speed;
  final double average;
  final double top;

  /// When the trip was last reset.
  final DateTime? since;
}

/// "12.3 m" below a kilometre, "1.24 km" above.
String formatDistance(double metres) =>
    metres < 1000 ? '${metres.toStringAsFixed(1)} m' : '${(metres / 1000).toStringAsFixed(2)} km';

/// "m:ss" below an hour, "h:mm:ss" above.
String formatDuration(double seconds) {
  final s = seconds.floor();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final rest = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$rest' : '$m:$rest';
}

/// The robot's internet check (`state.net`): a ping of [target] through its modem.
class NetStatus {
  const NetStatus({required this.online, this.ms, this.loss = 0, this.target = ''});

  /// Null unless the check reports whether the robot is online.
  static NetStatus? fromJson(Object? json) {
    if (json is! Map || json['online'] is! bool) return null;
    return NetStatus(
      online: json['online'] as bool,
      ms: asNum(json['ms']),
      loss: asNum(json['loss']) ?? 0,
      target: asStr(json['target']),
    );
  }

  /// One of the last two pings was answered.
  final bool online;

  /// Round trip of the last answer in ms; null offline.
  final double? ms;

  /// Share of the last pings that got no answer, in percent.
  final double loss;
  final String target;

  /// Online, but slow or losing a quarter of the pings.
  bool get poor => online && (loss >= 25 || (ms ?? 0) > 300);
}

/// The robot computer's load (`state.health`): percentages, memory in GB, hottest zone in C.
class SystemLoad {
  const SystemLoad({this.cpu, this.gpu, this.ram, this.ramUsed, this.ramTotal, this.temp});

  /// Null unless the health object carries at least one figure.
  static SystemLoad? fromJson(Object? json) {
    if (json is! Map) return null;
    final load = SystemLoad(
      cpu: asNum(json['cpu']),
      gpu: asNum(json['gpu']),
      ram: asNum(json['ram']),
      ramUsed: asNum(json['ram_used']),
      ramTotal: asNum(json['ram_total']),
      temp: asNum(json['temp']),
    );
    final figures = [load.cpu, load.gpu, load.ram, load.ramUsed, load.temp];
    return figures.every((v) => v == null) ? null : load;
  }

  final double? cpu;

  /// Null when the robot's computer reports no GPU load (a Mali GPU may not).
  final double? gpu;

  /// Memory in use: percent, and gigabytes used of the total.
  final double? ram;
  final double? ramUsed;
  final double? ramTotal;
  final double? temp;
}
