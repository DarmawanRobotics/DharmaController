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
