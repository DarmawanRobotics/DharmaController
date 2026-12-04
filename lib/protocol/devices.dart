import 'json_fields.dart';

/// `state.recorder` of the X30: the camera recorder on its perception host.
class RecorderStatus {
  const RecorderStatus({
    required this.on,
    this.reason = '',
    this.session = '',
    this.seconds = 0,
    this.frames = 0,
    this.chunks = 0,
    this.videos = 0,
    this.dropped = 0,
    this.streams = const [],
    this.freeGb,
    this.message = '',
    this.offline = false,
  });

  static RecorderStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    int count(String key) => asNum(json[key])?.round() ?? 0;
    return RecorderStatus(
      on: json['on'] == true,
      reason: asStr(json['reason']),
      session: asStr(json['session']),
      seconds: count('sec'),
      frames: count('frames'),
      chunks: count('chunks'),
      videos: count('videos'),
      dropped: count('dropped'),
      streams: asStrings(json['streams']),
      freeGb: asNum(json['free_gb']),
      message: asStr(json['msg']),
      offline: json['offline'] == true,
    );
  }

  /// Recording now.
  final bool on;

  /// patrol (a route runs) or manual (recorder_start).
  final String reason;

  /// The session's folder on the robot (`101500_patrol`).
  final String session;
  final int seconds;

  /// Raw thermal frames (.npz), acoustic chunks and MP4 segments written.
  final int frames;
  final int chunks;
  final int videos;
  final int dropped;

  /// Each camera stream and its state (`visible: recording`).
  final List<String> streams;
  final double? freeGb;
  final String message;

  /// No status from the recorder for a while.
  final bool offline;
}

/// `state.substation` of the X30: its inspection of thermal and partial discharge.
class SubstationStatus {
  const SubstationStatus({
    required this.state,
    this.site = '',
    this.points = 0,
    this.targets = 0,
    this.thermal = false,
    this.acoustic = false,
    this.current = '',
    this.last = '',
    this.severity = 'normal',
    this.ambient,
    this.message = '',
    this.offline = false,
  });

  static SubstationStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    return SubstationStatus(
      state: asStr(json['state'], 'idle'),
      site: asStr(json['site']),
      points: asNum(json['points'])?.round() ?? 0,
      targets: asNum(json['targets'])?.round() ?? 0,
      thermal: json['thermal'] == true,
      acoustic: json['acoustic'] == true,
      current: asStr(json['current']),
      last: asStr(json['last']),
      severity: asStr(json['severity'], 'normal'),
      ambient: asNum(json['ambient']),
      message: asStr(json['msg']),
      offline: json['offline'] == true,
    );
  }

  /// idle, inspecting or disabled.
  final String state;
  final String site;
  final int points;
  final int targets;

  /// The thermal camera and the acoustic camera are connected.
  final bool thermal;
  final bool acoustic;

  /// The point being inspected now, and the last one with its severity.
  final String current;
  final String last;

  /// normal, attention, warning or critical.
  final String severity;
  final double? ambient;
  final String message;
  final bool offline;
}

/// `state.ptz`: the pan-tilt-zoom camera's pose (degrees, zoom factor) and the poses taken into
/// the route being recorded.
class PtzStatus {
  const PtzStatus({required this.pan, required this.tilt, required this.zoom, this.poses = 0});

  static PtzStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final pan = asNum(json['pan']);
    final tilt = asNum(json['tilt']);
    if (pan == null || tilt == null) return null;
    return PtzStatus(
      pan: pan,
      tilt: tilt,
      zoom: asNum(json['zoom']) ?? 1,
      poses: asNum(json['poses'])?.round() ?? 0,
    );
  }

  final double pan;
  final double tilt;
  final double zoom;
  final int poses;
}
