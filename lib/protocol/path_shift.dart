import 'json_fields.dart';

/// `state.path_shift`: the standard path controller's way past an obstacle on the loaded route
/// (docs/briefs/path-shift.md). The robot slides sideways off the route, passes and comes back.
/// Metres beside the route, + left of the route's way, - right; a number the robot cannot give
/// is null.
class PathShift {
  const PathShift({this.active = false, this.offset, this.target, this.limit});

  /// Null unless [json] is an object: an older robot sends none, and nothing shows.
  static PathShift? fromJson(Object? json) {
    if (json is! Map) return null;
    return PathShift(
      active: json['active'] == true,
      offset: asNum(json['offset']),
      target: asNum(json['target']),
      limit: asNum(json['limit']),
    );
  }

  /// Path shift is passing obstacles on the route now; false with no route loaded and under
  /// NeuPAN (which steers around obstacles itself).
  final bool active;

  /// How far the robot is off the route now; 0 between passes.
  final double? offset;

  /// The offset the robot slides to.
  final double? target;

  /// The furthest the robot may go from the route; 0 while path shift is not active.
  final double? limit;

  /// The handheld shows it (the chip, the lane on the map): passing now, and off the route (or
  /// the robot cannot say how far).
  bool get shown => active && offset != 0;

  /// Still sliding to [target]: the two differ by more than the chip shows (two decimals), so a
  /// rounding on the robot's side is no slide.
  bool get sliding {
    final offset = this.offset, target = this.target;
    if (offset == null || target == null) return offset != target;
    return (target - offset).abs() >= 0.005;
  }

  @override
  bool operator ==(Object other) =>
      other is PathShift &&
      other.active == active &&
      other.offset == offset &&
      other.target == target &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(active, offset, target, limit);
}
