/// The robot's path controllers (docs/briefs/neupan.md): who computes the velocity while a route
/// runs. NeuPAN drives straight off the raw LiDAR points, around obstacles; the standard one
/// follows the route and stops at them.
library;

import 'json_fields.dart';
import 'robot_state.dart';
import 'welcome.dart';

/// The names of the path controllers, as `controllers`, `controller` and `set_controller` say
/// them.
abstract final class PathController {
  /// The standard one: it follows the route and stops at an obstacle.
  static const standard = 'holonomic';

  /// NeuPAN: it steers around obstacles on the raw LiDAR points.
  static const neupan = 'neupan';
}

/// `state.neupan`, while NeuPAN drives the routes: its last optimisation, the nearest obstacle,
/// whether it holds the robot, and the lane it drives beside the route.
class NeupanStatus {
  const NeupanStatus({this.solveMs, this.minDistance, this.ok = true, this.lane});

  /// Above this many milliseconds an optimisation is slow: its time shows amber.
  static const slowMs = 100.0;

  /// Null unless [json] is an object; a field that is missing or no number is null.
  static NeupanStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    return NeupanStatus(
      solveMs: asNum(json['solve_ms']),
      minDistance: asNum(json['min_distance']),
      // only the robot's own false says it holds
      ok: json['ok'] != false,
      lane: asNum(json['lane']),
    );
  }

  /// How long the last optimisation took, ms.
  final double? solveMs;

  /// The closest obstacle point to the body, m; null when none is in range.
  final double? minDistance;

  /// False when the solver failed and the robot holds.
  final bool ok;

  /// How far beside the route NeuPAN drives now, m, + left of the route's way (as path shift's
  /// offset); null from a robot that does not say (docs/briefs/path-shift.md).
  final double? lane;

  /// The last optimisation took more than [slowMs].
  bool get slow => (solveMs ?? 0) > slowMs;
}

/// What the robot says of its path controllers: the welcome offers them (as far as the newest
/// state still lists them), the state says which one drives now (the welcome's until a state
/// says).
class PathControllers {
  const PathControllers({this.offered = const [], this.active = ''});

  factory PathControllers.of(Welcome? welcome, RobotState state) {
    final listed = state.controllers;
    return PathControllers(
      offered: [
        for (final name in welcome?.controllers ?? const <String>[])
          if (listed == null || listed.contains(name)) name,
      ],
      active: state.controller ?? welcome?.controller ?? '',
    );
  }

  /// The path controllers the robot offers, in its order; empty from a robot that offers none.
  final List<String> offered;

  /// The one that drives the routes now; empty while the robot does not say.
  final String active;

  /// NeuPAN is offered: only then does the handheld show anything of it.
  bool get neupan => offered.contains(PathController.neupan);

  /// Both sides of the switch are offered: Standard and NeuPAN.
  bool get switchable => neupan && offered.contains(PathController.standard);
}
