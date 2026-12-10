/// The layers a robot draws on the map besides the route and the trail (docs/protocol-v2.md,
/// "Layers"): the live scan, the map built from its registered clouds, and its protective field.
library;

import 'dart:math' as math;

import 'json_fields.dart';

/// The names of the layers, as the welcome's `layers`, the stream selection and the robot
/// state's `layers` say them.
abstract final class Layers {
  /// The live scan (`M_LS_NA_1`), robot frame.
  static const lidar = 'lidar';

  /// The map of FAST-LIO's registered clouds (`M_LM_NA_1`), map frame.
  static const map = 'map';

  /// The protective field's view (`M_FV_NA_1`), robot frame.
  static const field = 'field';

  /// What the side cameras see beside the body (`M_SC_NA_1`, proposed), robot frame. Off each
  /// session, never kept per robot; information only, never a field stop.
  static const sideCamera = 'side_camera';

  /// The layers kept per robot, in the order the map's toggles show them: Peta, LiDAR, Field.
  /// The side camera's toggle comes after them.
  static const all = [map, lidar, field];
}

/// One layer as the robot state's `layers` says it.
class LayerStatus {
  const LayerStatus({required this.state, this.points, this.voxel, this.reason = ''});

  /// The states the robot sends; anything else reads as [ok].
  static const states = {'off', 'ok', 'waiting', 'unavailable'};

  /// The layers of the state's `layers` object, by name; empty when it sends none (an older
  /// bridge). A layer that is no object is left out.
  static Map<String, LayerStatus> mapFromJson(Object? json) {
    if (json is! Map) return const {};
    final out = <String, LayerStatus>{};
    for (final MapEntry(:key, :value) in json.entries) {
      if (key is! String || value is! Map) continue;
      final state = asStr(value['state'], 'ok');
      out[key] = LayerStatus(
        state: states.contains(state) ? state : 'ok',
        points: asNum(value['points'])?.round(),
        voxel: asNum(value['voxel']),
        reason: asStr(value['reason']).split('\n').first.trim(),
      );
    }
    return Map.unmodifiable(out);
  }

  /// `off` (no session wants it), `ok` (sent lately), `waiting` (wanted, nothing to send yet) or
  /// `unavailable` (this robot has no such layer).
  final String state;

  /// The map's voxels kept, and their size in metres; null when the robot does not say.
  final int? points;
  final double? voxel;

  /// Why the layer waits or is unavailable: one line in English, as the robot says it; empty when
  /// it says nothing.
  final String reason;

  /// Waiting or unavailable: the map's toggle carries a note, never an error.
  bool get pending => state == 'waiting' || state == 'unavailable';
}

/// One obstacle of the field view: the safety scan's nearest point in one sector, in the robot
/// frame, and how it holds the robot back.
class FieldPoint {
  const FieldPoint(this.x, this.y, this.level, {this.still});

  final double x;
  final double y;

  /// 2 in the stop zone (it stops the robot), 1 in the limited zone (it slows it), 0 outside.
  final int level;

  /// The field view's `static` for this point: true a still obstacle (passed closely), false a
  /// moving one (the full field); null when the view says neither.
  final bool? still;
}

/// The protective field's sizes (docs/protocol-v2.md, "Protective field size"): the field view's
/// `settings` (what the robot uses now) and the data of the answer to `field_size`. Metres, the
/// turn's margin in radians.
class FieldSize {
  const FieldSize({
    required this.margin,
    required this.remoteMargin,
    required this.lateralMargin,
    required this.yawMargin,
    this.inRemote,
    this.saved,
  });

  /// The sizes by their names, as `field_size`'s arguments and the robot's JSON say them.
  static const names = ['margin', 'remote_margin', 'lateral_margin', 'yaw_margin'];

  /// The sizes in [json]; null when it is no object, or a size is missing or no number.
  static FieldSize? fromJson(Object? json) {
    if (json is! Map) return null;
    final sizes = [for (final name in names) asNum(json[name])];
    if (sizes.contains(null)) return null;
    final inRemote = json['in_remote'], saved = json['saved'];
    return FieldSize(
      margin: sizes[0]!,
      remoteMargin: sizes[1]!,
      lateralMargin: sizes[2]!,
      yawMargin: sizes[3]!,
      inRemote: inRemote is bool ? inRemote : null,
      saved: saved is bool ? saved : null,
    );
  }

  /// The gap kept ahead of the body in AUTO, and in REMOTE (m).
  final double margin;
  final double remoteMargin;

  /// The extra width beside the body, on both sides (m).
  final double lateralMargin;

  /// How far a turn stops short of a contact (rad).
  final double yawMargin;

  /// [remoteMargin] is in use (the robot is in REMOTE), else [margin]; null when the robot does
  /// not say (the answer's data).
  final bool? inRemote;

  /// The answer's data: false when the sizes apply now but the robot could not save them (they
  /// are lost at the next restart), true when saved; null when it does not say (a read, the field
  /// view, an older robot).
  final bool? saved;

  /// The size named [name] ([names]).
  double operator [](String name) => switch (name) {
    'margin' => margin,
    'remote_margin' => remoteMargin,
    'lateral_margin' => lateralMargin,
    'yaw_margin' => yawMargin,
    _ => throw ArgumentError.value(name, 'name'),
  };

  /// The same sizes, with [inRemote] as [inRemote] says.
  FieldSize withInRemote(bool? inRemote) => FieldSize(
    margin: margin,
    remoteMargin: remoteMargin,
    lateralMargin: lateralMargin,
    yawMargin: yawMargin,
    inRemote: inRemote,
    saved: saved,
  );
}

/// What the protective field does now and why (`M_FV_NA_1`, docs/protocol-v2.md): its zones as
/// the controller uses them, the obstacles in them and the directions it cannot see. Robot frame
/// (x ahead, y left), metres, angles in radians.
class FieldView {
  const FieldView({
    required this.state,
    required this.at,
    this.speed = 0,
    this.heading,
    this.stop = 0,
    this.limited = 0,
    this.stopZone = const [],
    this.limitedZone = const [],
    this.points = const [],
    this.blind = const [],
    this.sector = 0,
    this.settings,
    this.why,
  });

  /// The words of `state`.
  static const states = {'off', 'clear', 'limited', 'stop', 'stale', 'blind'};

  /// The view in [json], come at [at]; null when it is no field view (no object, another `t`, no
  /// known `state`). A broken zone, point or angle is left out.
  static FieldView? fromJson(Object? json, {required DateTime at}) {
    if (json is! Map) return null;
    final t = json['t'];
    if (t != null && t != 'field') return null;
    final state = json['state'];
    if (state is! String || !states.contains(state)) return null;
    return FieldView(
      state: state,
      at: at,
      speed: asNum(json['speed']) ?? 0,
      heading: asNum(json['heading']),
      stop: asNum(json['stop']) ?? 0,
      limited: asNum(json['limited']) ?? 0,
      stopZone: _polygon(json['stop_zone']),
      limitedZone: _polygon(json['limited_zone']),
      points: _points(json['points'], json['static']),
      blind: [
        if (json['blind'] case final List angles)
          for (final angle in angles) ?asNum(angle),
      ],
      sector: math.max(0, asNum(json['sector']) ?? 0),
      settings: FieldSize.fromJson(json['settings']),
      why: state == 'stop' || state == 'limited' ? _why(json['why']) : null,
    );
  }

  static List<(double, double)> _polygon(Object? json) {
    if (json is! List) return const [];
    final out = <(double, double)>[];
    for (final vertex in json) {
      if (vertex is! List || vertex.length < 2) continue;
      final x = asNum(vertex[0]), y = asNum(vertex[1]);
      if (x != null && y != null) out.add((x, y));
    }
    // fewer than three corners close no area
    return out.length < 3 ? const [] : out;
  }

  static String? _why(Object? json) {
    final text = json is String ? json.trim() : '';
    return text.isEmpty ? null : text;
  }

  /// The points of [json], each with its entry of [still] (`static`): that list is used only
  /// when it is as long as the points and all booleans, else no point says still or moving.
  static List<FieldPoint> _points(Object? json, [Object? still]) {
    if (json is! List) return const [];
    final flags = still is List && still.length == json.length && still.every((v) => v is bool)
        ? still
        : null;
    final out = <FieldPoint>[];
    for (var i = 0; i < json.length; i++) {
      final point = json[i];
      if (point is! List || point.length < 3) continue;
      final x = asNum(point[0]), y = asNum(point[1]), level = asNum(point[2]);
      if (x != null && y != null && level != null) {
        out.add(FieldPoint(x, y, level.round(), still: flags?[i] as bool?));
      }
    }
    return out;
  }

  /// `off`, `clear`, `limited`, `stop`, `stale` or `blind`, as the robot's `control/status`.
  final String state;

  /// When it came, by the client's clock: a view older than 2 s is no longer shown.
  final DateTime at;

  /// The commanded speed (m/s) the zones are drawn for; 0 while standing.
  final double speed;

  /// The direction of the commanded motion in the robot frame; null while standing or turning
  /// in place.
  final double? heading;

  /// How far beyond the body (m) an obstacle along the motion stops the robot, and slows it.
  final double stop;
  final double limited;

  /// The body swept [stop] and [limited] along [heading]: counter-clockwise polygons, closed
  /// implicitly; [limitedZone] contains [stopZone]. Empty while the field is stale or off.
  final List<(double, double)> stopZone;
  final List<(double, double)> limitedZone;

  /// The safety scan's nearest obstacle per sector.
  final List<FieldPoint> points;

  /// The centre angles of the sectors without data (a LiDAR blocked or silent), each [sector]
  /// wide.
  final List<double> blind;
  final double sector;

  /// The field's sizes in use right now (also after a change by another handheld or a restart):
  /// the truth, not what the handheld last sent; null when the robot sends none, or none whole.
  final FieldSize? settings;

  /// Why the field stops or slows the robot now, the robot's own English (a diagnostic); null
  /// unless [state] is `stop` or `limited` and the robot sent it, and when empty.
  final String? why;

  /// The points say which obstacles are still (`static`): the map colours them and shows the
  /// legend.
  bool get hasStatic => points.any((point) => point.still != null);
}
