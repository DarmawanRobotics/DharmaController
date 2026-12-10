/// The S10's optional safety features (docs/briefs/s10-features.md, s10-static-pivot.md,
/// docs/protocol-v2.md "Features"): the `features` command's answer, the state's `side_camera`
/// and the `side_camera` layer.
library;

import 'json_fields.dart';

/// The features and their numeric keys, as the `features` command names them.
abstract final class FeatureKeys {
  static const makeRoom = 'make_room';
  static const retreat = 'retreat';
  static const sideCamera = 'side_camera';
  static const staticPass = 'static_pass';
  static const pivot = 'pivot';
  static const detour = 'detour';
  static const all = [makeRoom, retreat, sideCamera, staticPass, pivot, detour];

  /// The steppers of each feature, in the tab's order.
  static const numbers = {
    makeRoom: ['pre_turn_distance', 'max_distance'],
    retreat: ['distance', 'max_angle_deg', 'after_sec'],
    sideCamera: <String>[],
    staticPass: ['margin', 'lateral_margin', 'slow_distance', 'slow_speed'],
    pivot: ['min_rate'],
    detour: ['max_offset'],
  };
}

/// One feature as the answer's data says it: on or off, its numbers, and the side camera's mode.
class Feature {
  const Feature({required this.enabled, this.numbers = const {}, this.mode = ''});

  final bool enabled;

  /// The feature's numeric keys the robot said: m, degrees for `max_angle_deg`, s for
  /// `after_sec`, m/s for `slow_speed`, rad/s for `min_rate`.
  final Map<String, double> numbers;

  /// `side_camera.mode` (`shadow`); empty for the others.
  final String mode;
}

/// The data of an ok answer to `features`: the available features, and `saved` after a change.
class Features {
  const Features(this.features, {this.saved});

  /// The features with `"available": true`, by name; one absent or unavailable is left out.
  static Features? fromJson(Object? json) {
    if (json is! Map) return null;
    final out = <String, Feature>{};
    for (final name in FeatureKeys.all) {
      final value = json[name];
      if (value is! Map || value['available'] != true) continue;
      out[name] = Feature(
        enabled: value['enabled'] == true,
        numbers: {for (final key in FeatureKeys.numbers[name]!) key: ?asNum(value[key])},
        mode: asStr(value['mode']),
      );
    }
    final saved = json['saved'];
    return Features(Map.unmodifiable(out), saved: saved is bool ? saved : null);
  }

  final Map<String, Feature> features;

  /// False when the change applies now but is lost at the next restart; null when unsaid.
  final bool? saved;
}

/// The state's `side_camera`: `ok`, `degraded`, `down`, `off` or `learning`, the frames per
/// second of each camera, the obstacles seen and the mode.
class SideCameraStatus {
  const SideCameraStatus({
    required this.state,
    this.fps = const [],
    this.obstacles,
    this.mode = '',
  });

  static SideCameraStatus? fromJson(Object? json) {
    if (json is! Map || json['state'] is! String) return null;
    return SideCameraStatus(
      state: json['state'] as String,
      fps: [
        if (json['fps'] case final List fps)
          for (final value in fps) ?asNum(value),
      ],
      obstacles: asNum(json['obstacles'])?.round(),
      mode: asStr(json['mode']),
    );
  }

  final String state;
  final List<double> fps;
  final int? obstacles;
  final String mode;

  /// The drive screen's amber chip shows: a camera below 1 fps or reconnecting, or no frames.
  bool get troubled => state == 'degraded' || state == 'down';

  @override
  bool operator ==(Object other) =>
      other is SideCameraStatus &&
      other.state == state &&
      other.obstacles == obstacles &&
      other.mode == mode &&
      other.fps.join(',') == fps.join(',');

  @override
  int get hashCode => Object.hash(state, obstacles, mode, fps.join(','));
}

/// One point the side cameras see, robot frame (m); [near]: an obstacle somewhere between the
/// body and it.
class SideCameraPoint {
  const SideCameraPoint(this.x, this.y, this.near);

  final double x;
  final double y;
  final bool near;
}

/// A frame of the `side_camera` layer: `{"layer": "side_camera", "points": [[x, y], ...],
/// "near": [false, ...]}`, robot frame, come at [at]. Information only, never a field stop.
class SideCameraView {
  const SideCameraView(this.points, {required this.at});

  /// Null when [json] is no object or names another layer; a broken point is left out.
  static SideCameraView? fromJson(Object? json, {required DateTime at}) {
    if (json is! Map) return null;
    final layer = json['layer'];
    if (layer != null && layer != 'side_camera') return null;
    final points = json['points'], near = json['near'];
    final out = <SideCameraPoint>[];
    if (points is List) {
      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        if (point is! List || point.length < 2) continue;
        final x = asNum(point[0]), y = asNum(point[1]);
        if (x == null || y == null) continue;
        out.add(SideCameraPoint(x, y, near is List && i < near.length && near[i] == true));
      }
    }
    return SideCameraView(out, at: at);
  }

  final List<SideCameraPoint> points;
  final DateTime at;
}
