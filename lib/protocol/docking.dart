import 'json_fields.dart';

/// Charging from the site's charging point (`state.docking`): what the docking does now, in the
/// robot's words, and whether the robot charges.
class DockingStatus {
  const DockingStatus({this.state = 'idle', this.message = '', this.charging});

  /// The docking states.
  static const states = {'idle', 'going', 'aligning', 'program', 'docked', 'undocking', 'failed'};

  /// From the state's `docking` object, or null when the robot sends none.
  static DockingStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final state = asStr(json['state'], 'idle');
    return DockingStatus(
      state: states.contains(state) ? state : 'idle',
      message: asStr(json['message']),
      charging: json['charging'] is bool ? json['charging'] as bool : null,
    );
  }

  /// idle, going (to the charging point), aligning (turning to its heading), program (the
  /// robot's own docking and charging program runs: Dharma leaves it alone), docked, undocking
  /// (the robot's own program leaves the dock) or failed.
  final String state;

  /// What the docking says about it now (why it failed, what it waits for).
  final String message;

  /// The robot charges; null when it does not say.
  final bool? charging;

  bool get idle => state == 'idle';

  /// The robot's own program has the robot (on the dock, or leaving it): nothing but the e-stop
  /// may command it, and an e-stop aborts that program.
  bool get locks => state == 'program' || state == 'undocking';

  /// Dharma drives the robot to the charging point now: a cancel stops it.
  bool get approaching => state == 'going' || state == 'aligning';
}

/// A patrol from the dock (`state.dock_patrol`): the bridge leaves the dock, runs the loaded
/// route and docks again at the active site's charging point by itself; the handheld starts it,
/// shows where it is and ends it. The state keeps the last one until the next one starts, so an
/// end phase is not a patrol under way.
class DockPatrol {
  const DockPatrol({required this.phase, this.message = '', this.route = ''});

  /// The phases while it runs: the robot's own program leaves the dock (undocking), the bridge
  /// waits for AUTO and localization and starts the route (starting), the route runs
  /// (patrolling), docking drives to the charging point (returning), then aligns and starts the
  /// robot's own charging program (docking).
  static const runningPhases = {'undocking', 'starting', 'patrolling', 'returning', 'docking'};

  /// The phases it ends in: on the dock (docked), failed ([message] says why), or ended by the
  /// operator (cancelled).
  static const endPhases = {'docked', 'failed', 'cancelled'};

  /// From the state's `dock_patrol` object, or null when the state has none (no patrol from the
  /// dock ran since the bridge started, or a bridge without it).
  static DockPatrol? fromJson(Object? json) {
    if (json is! Map) return null;
    return DockPatrol(
      phase: asStr(json['phase']),
      message: asStr(json['message']),
      route: asStr(json['route']),
    );
  }

  /// One of [runningPhases] or [endPhases]; another one (of a later bridge) is neither.
  final String phase;

  /// What the phase waits for, docking's words while it drives to the dock, or why it ended.
  final String message;

  /// The route's file (`20261015_093012.csv`).
  final String route;

  /// It runs: ending it is the way to start anything else.
  bool get running => runningPhases.contains(phase);

  /// It has ended: on the dock, failed or cancelled.
  bool get ended => endPhases.contains(phase);
}
