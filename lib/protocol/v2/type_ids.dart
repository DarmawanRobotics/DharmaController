/// What an ASDU of the teleop protocol v2 carries and why it is sent (docs/protocol-v2.md,
/// section 5), named in the manner of IEC 60870-5-104: `M_` for the monitor direction (robot
/// to handheld), `C_` for the control direction and its confirmations.
library;

enum TypeId {
  /// The robot's state, the fields of v1 `state` as JSON.
  robotState(1, 'M_RS_NA_1'),

  /// A segment of a camera frame (JPEG).
  cameraFrame(2, 'M_CF_NA_1'),

  /// A segment of a lidar scan.
  lidarScan(3, 'M_LS_NA_1'),

  /// A segment of the loaded route.
  routePoints(4, 'M_RP_NA_1'),

  /// A segment of the map: the registered clouds' points near the robot, map frame.
  lidarMap(5, 'M_LM_NA_1'),

  /// A segment of the protective field's view: its zones and obstacles, robot frame.
  fieldView(6, 'M_FV_NA_1'),

  /// A segment of NeuPAN's plan: the poses it drives next (docs/briefs/neupan.md).
  neupanPlan(7, 'M_NP_NA_1'),

  /// A segment of the side cameras' obstacle points, robot frame (docs/briefs/s10-features.md;
  /// proposed, the robot has not built it yet).
  sideCamera(8, 'M_SC_NA_1'),

  /// The sticks: vx, vy, wz.
  joystick(45, 'C_JS_NA_1'),

  /// The pan-tilt-zoom camera's speeds.
  panTiltZoom(46, 'C_PT_NA_1'),

  /// A command by name, and the robot's answers to it.
  namedCommand(47, 'C_NC_NA_1'),

  /// Which streams the handheld wants.
  streamSelection(48, 'C_SS_NA_1'),

  /// The handheld opens the session (name, password, streams); the robot welcomes or refuses.
  sessionOpen(100, 'C_SO_NA_1'),

  /// A time that comes back: the round trip.
  test(104, 'C_TS_NA_1');

  const TypeId(this.id, this.label);

  final int id;

  /// Its name in the specification.
  final String label;

  static TypeId? of(int id) {
    for (final type in values) {
      if (type.id == id) return type;
    }
    return null;
  }
}

/// The cause of transmission.
enum Cause {
  /// Sent at its own rate: state, camera, lidar, map, field view, NeuPAN's plan.
  periodic(1),

  /// Sent because it changed.
  spontaneous(3),

  /// Sent because the session asked for it.
  request(5),

  /// The handheld asks.
  activation(6),

  /// The robot took what was asked (negative: refused).
  confirmation(7),

  /// What was asked has ended (negative: failed).
  termination(10);

  const Cause(this.code);

  final int code;

  static Cause? of(int code) {
    for (final cause in values) {
      if (cause.code == code) return cause;
    }
    return null;
  }
}
