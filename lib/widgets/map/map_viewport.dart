import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// What the map shows.
enum MapMode {
  /// The loaded route, where the robot has been and the robot.
  fit,

  /// A fixed span around the robot, moving with it.
  follow,

  /// Where the operator dragged and zoomed it.
  free,
}

/// [angle] in (-pi, pi].
double wrapAngle(double angle) => math.atan2(math.sin(angle), math.cos(angle));

/// The map's view, shared by the big and the small map and the buttons under the small one.
class MapViewport extends ChangeNotifier {
  static const minSpan = 2.0;
  static const maxSpan = 5000.0;

  MapMode _mode = MapMode.fit;
  Offset _center = Offset.zero;
  double _span = 12;
  double _rotation = 0;
  bool _headingUp = false;

  MapMode get mode => _mode;

  /// Middle of the view in map metres (free mode).
  Offset get center => _center;

  /// Metres across the shorter side of the view (follow and free mode).
  double get span => _span;

  /// The map turned by hand, radians counter-clockwise; 0 is north up (map y up, x right).
  double get rotation => _rotation;

  /// The map turns with the robot, which then always drives up the screen.
  bool get headingUp => _headingUp;

  /// The turn of the map on screen while the robot heads [yaw] (map frame).
  double rotationFor(double? yaw) =>
      _headingUp && yaw != null ? wrapAngle(math.pi / 2 - yaw) : _rotation;

  static double clampSpan(double span) => math.min(maxSpan, math.max(minSpan, span));

  void fit() => _set(MapMode.fit, _center, _span, headingUp: false);

  void follow() => _set(MapMode.follow, _center, _span);

  /// Zoom (and turn) while following the robot.
  void zoom(double span, {double? rotation}) => _set(
    MapMode.follow,
    _center,
    span,
    rotation: rotation,
    headingUp: rotation == null ? null : false,
  );

  /// Show [center] with [span] metres across the shorter side, turned by [rotation].
  void moveTo(Offset center, double span, double rotation) =>
      _set(MapMode.free, center, span, rotation: rotation, headingUp: false);

  /// North up again.
  void northUp() => _set(_mode, _center, _span, rotation: 0, headingUp: false);

  /// Follow the robot with its heading up.
  void trackHeading() => _set(MapMode.follow, _center, _span, headingUp: true);

  void _set(MapMode mode, Offset center, double span, {double? rotation, bool? headingUp}) {
    _mode = mode;
    _center = center;
    _span = clampSpan(span);
    if (rotation != null) _rotation = wrapAngle(rotation);
    if (headingUp != null) _headingUp = headingUp;
    notifyListeners();
  }
}
