import 'dart:math' as math;

import 'json_fields.dart';

class RoutePoint {
  const RoutePoint(this.x, this.y, this.dwell);

  final double x;
  final double y;

  /// Seconds the robot inspects here; 0 for a plain waypoint.
  final double dwell;

  bool get isStop => dwell > 0;
}

/// `state.speed`: the patrol speed and the range the handheld may set, m/s.
class PatrolSpeed {
  const PatrolSpeed(this.target, this.min, this.max);

  /// Null unless all three are numbers and 0 < min <= max.
  static PatrolSpeed? fromJson(Object? json) {
    if (json is! Map) return null;
    final target = asNum(json['target']);
    final low = asNum(json['min']);
    final high = asNum(json['max']);
    if (target == null || low == null || high == null || low <= 0 || high < low) return null;
    return PatrolSpeed(target, low, high);
  }

  final double target;
  final double min;
  final double max;
}

/// A recorded route as `list_routes` or `route_info` describe it: its file, and when the robot
/// says, its points (map frame, dwell seconds at stop points) and when it was recorded. An older
/// robot lists only the files.
class RouteInfo {
  const RouteInfo({required this.file, this.name = '', this.points, this.created});

  /// From a file name, or an object {file, name, points: [[x, y, dwell], ...], created}.
  static RouteInfo? fromJson(Object? json) {
    if (json is String && json.isNotEmpty) return RouteInfo(file: json);
    if (json is! Map || json['file'] is! String) return null;
    final raw = json['points'];
    List<RoutePoint>? points;
    if (raw is List) {
      points = [
        for (final p in raw)
          if (p is List && p.length >= 2 && asNum(p[0]) != null && asNum(p[1]) != null)
            RoutePoint(asNum(p[0])!, asNum(p[1])!, p.length > 2 ? asNum(p[2]) ?? 0 : 0),
      ];
    }
    final created = asNum(json['created']);
    return RouteInfo(
      file: json['file'] as String,
      name: asStr(json['name']),
      points: points,
      created: created != null && created > 0
          ? DateTime.fromMillisecondsSinceEpoch((created * 1000).round())
          : null,
    );
  }

  final String file;

  /// A name of its own, when it was given one.
  final String name;

  /// Null until the robot described it.
  final List<RoutePoint>? points;
  final DateTime? created;

  /// When it was recorded: from its path, a recording being named after the time it started
  /// (`2026-10-15/093012_path.csv`, Dharma's `2026-10-15_09-30-12.csv`; a name given in that form
  /// then reads as its title says), else as the robot says (the time its file was made).
  DateTime? get recorded {
    final m = _recordedAt.firstMatch(file);
    if (m == null) return created;
    final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
  }

  /// The file's own name, without its folder and `.csv`: the name the robot keeps it under.
  String get stem => file.split('/').last.replaceAll(_csv, '');

  /// A name for it from its file: the [stem], without the `_path` of a recorded route's own
  /// (`093012_path.csv`); a name given to it stays whole.
  String get baseName {
    final stem = this.stem;
    return _pathStem.hasMatch(stem) ? stem.substring(0, stem.length - 5) : stem;
  }

  // compiled once: a list of routes asks every route these, each time it is sorted or built
  static final _recordedAt = RegExp(r'(\d{4})-(\d{2})-(\d{2})[/_](\d{2})-?(\d{2})-?(\d{2})');
  static final _csv = RegExp(r'\.csv$');
  static final _pathStem = RegExp(r'^\d+_path$');

  /// It still has the name it was recorded under, none given to it: the dummy's time and `_path`
  /// (`093012_path`), or Dharma's date and time (`2026-10-15_09-30-12`, `-1` after it when two
  /// share a second).
  bool get recordedName => _recorded.hasMatch(stem);

  static final _recorded = RegExp(r'^(\d+_path|\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}(-\d+)?)$');

  /// Metres along it.
  double get length {
    final p = points;
    if (p == null || p.length < 2) return 0;
    var sum = 0.0;
    for (var i = 1; i < p.length; i++) {
      final dx = p[i].x - p[i - 1].x, dy = p[i].y - p[i - 1].y;
      sum += math.sqrt(dx * dx + dy * dy);
    }
    return sum;
  }

  int get stops => points?.where((p) => p.isStop).length ?? 0;

  /// Seconds spent at its stop points.
  double get dwell => points?.fold<double>(0, (sum, p) => sum + p.dwell) ?? 0;

  RouteInfo withPoints(List<RoutePoint> points, {DateTime? created}) =>
      RouteInfo(file: file, name: name, points: points, created: created ?? this.created);
}
