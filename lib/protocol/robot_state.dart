import 'devices.dart';
import 'docking.dart';
import 'inspection.dart';
import 'json_fields.dart';
import 'layers.dart';
import 'navigation.dart';
import 'neupan.dart';
import 'path_shift.dart';
import 'perception.dart';
import 'site_tags.dart';
import 'sites.dart';
import 'telemetry.dart';

class Pose {
  const Pose(this.x, this.y, this.yaw);

  final double x;
  final double y;
  final double yaw;
}

class Battery {
  const Battery({this.percent, this.voltage, this.current, this.temperature, this.minutes});

  final double? percent;
  final double? voltage;
  final double? current;
  final double? temperature;

  /// Minutes left, when the robot says (`battery.min`).
  final double? minutes;
}

/// One `state` telemetry message (10 Hz).
class RobotState {
  const RobotState({
    this.seq = 0,
    this.pose,
    this.mode = 'auto',
    this.nav = 'NAV_INACTIVE',
    this.navMessage = '',
    this.mission = '',
    this.localization = 'none',
    this.recording = false,
    this.battery,
    this.driverLevel,
    this.driverMessage = '',
    this.cmd = const [0.0, 0.0, 0.0],
    this.healthOk,
    this.healthIssues = const [],
    this.estop = false,
    this.field,
    this.speedScale,
    this.docking,
    this.dockPatrol,
    this.site,
    this.mapping,
    this.tags = const [],
    this.siteTags,
    this.tagsSeen = const [],
    this.inspection,
    this.people,
    this.load,
    this.speed,
    this.trip,
    this.net,
    this.camera = '',
    this.recorder,
    this.substation,
    this.ptz,
    this.layers = const {},
    this.controllers,
    this.controller,
    this.neupan,
    this.pathShift,
  });

  factory RobotState.fromJson(Map<String, dynamic> json) {
    final pose = json['pose'];
    final battery = json['battery'];
    final driver = json['driver'];
    final health = json['health'];
    final cmd = json['cmd'];
    return RobotState(
      seq: json['seq'] is int ? json['seq'] as int : 0,
      pose: pose is List && pose.length == 3 && pose.every((v) => asNum(v) != null)
          ? Pose(asNum(pose[0])!, asNum(pose[1])!, asNum(pose[2])!)
          : null,
      mode: asStr(json['mode'], 'auto'),
      nav: asStr(json['nav'], 'NAV_INACTIVE'),
      navMessage: asStr(json['nav_msg']),
      mission: asStr(json['mission']),
      localization: asStr(json['localization'], 'none'),
      recording: json['recording'] == true,
      battery: battery is Map
          ? Battery(
              percent: asNum(battery['pct']),
              voltage: asNum(battery['v']),
              current: asNum(battery['a']),
              temperature: asNum(battery['temp']),
              minutes: asNum(battery['min']),
            )
          : null,
      driverLevel: driver is Map && driver['level'] is int ? driver['level'] as int : null,
      driverMessage: driver is Map ? asStr(driver['msg']) : '',
      cmd: cmd is List && cmd.length == 3
          ? cmd.map((v) => asNum(v) ?? 0.0).toList()
          : const [0.0, 0.0, 0.0],
      healthOk: health is Map ? health['ok'] == true : null,
      healthIssues: health is Map ? asStrings(health['issues']) : const [],
      estop: json['estop'] == true,
      field: json['field'] is String ? json['field'] as String : null,
      speedScale: asNum(json['speed_scale']),
      docking: DockingStatus.fromJson(json['docking']),
      dockPatrol: DockPatrol.fromJson(json['dock_patrol']),
      site: json['site'] is String ? json['site'] as String : null,
      mapping: MappingState.fromJson(json['mapping']),
      tags: tagsFrom(json['tags']),
      siteTags: siteTagsFrom(json['tags']),
      tagsSeen: asStrings(json['tags_seen']),
      inspection: InspectionStatus.fromJson(json['inspection']),
      people: PeopleStatus.fromJson(json['people']),
      load: SystemLoad.fromJson(health),
      speed: PatrolSpeed.fromJson(json['speed']),
      trip: TripStatus.fromJson(json['trip']),
      net: NetStatus.fromJson(json['net']),
      camera: asStr(json['camera']),
      recorder: RecorderStatus.fromJson(json['recorder']),
      substation: SubstationStatus.fromJson(json['substation']),
      ptz: PtzStatus.fromJson(json['ptz']),
      layers: LayerStatus.mapFromJson(json['layers']),
      controllers: json['controllers'] is List ? asStrings(json['controllers']) : null,
      controller: json['controller'] is String ? json['controller'] as String : null,
      neupan: NeupanStatus.fromJson(json['neupan']),
      pathShift: PathShift.fromJson(json['path_shift']),
    );
  }

  final int seq;
  final Pose? pose;

  /// `auto` (navigation drives) or `remote` (the handheld drives).
  final String mode;
  final String nav;
  final String navMessage;
  final String mission;
  final String localization;
  final bool recording;
  final Battery? battery;
  final int? driverLevel;
  final String driverMessage;

  /// Velocity actually sent to the robot [vx, vy, wz].
  final List<double> cmd;
  final bool? healthOk;
  final List<String> healthIssues;
  final bool estop;

  /// Protective field: clear, limited (an obstacle slows the robot), stop, stale or blind (no
  /// scan to trust), off, or null.
  final String? field;

  /// The share of the asked speed the robot keeps (0..1) while its field slows it; null when the
  /// robot does not say.
  final double? speedScale;

  /// Charging from the charging point; null on a robot without the docking.
  final DockingStatus? docking;

  /// The last patrol from the dock since the bridge started, running or ended; null before one
  /// ran, and on a robot without it.
  final DockPatrol? dockPatrol;

  /// The active site (one place the robot works, a mall): its routes are the ones recorded,
  /// listed and loaded. Empty when none is active; null from a robot without sites.
  final String? site;

  /// The mapping under way; null while the robot maps nothing.
  final MappingState? mapping;

  /// AprilTags the robot sees in the camera image now (an older robot's `tags`: rows of corners).
  final List<Tag> tags;

  /// The active site's tags (`tags` as a list of objects, docs/briefs/tag-record.md), sorted by
  /// name; null while the robot does not say (an older robot), empty when the site has none.
  /// Not every state carries them: the client keeps the last of the session ([withSiteTags]).
  final List<SiteTag>? siteTags;

  /// The names of the declared tags a camera sees now (`tags_seen`, sorted); empty when no tag is
  /// in view (the key absent) or the robot does not say. Each state says it anew: never kept.
  final List<String> tagsSeen;

  /// The VLM floor inspection; null when the robot runs none.
  final InspectionStatus? inspection;

  /// Person detection; null when the robot runs none.
  final PeopleStatus? people;

  /// CPU, GPU and memory use of the robot's computer, from its health monitor.
  final SystemLoad? load;

  /// Patrol speed of the navigation; null when navigation does not run.
  final PatrolSpeed? speed;

  /// Distance and speeds since the last trip_reset, counted on the robot; null on a robot
  /// without the trip meter.
  final TripStatus? trip;

  /// The robot's own internet (a ping through its modem); null when it does not check.
  final NetStatus? net;

  /// The camera the robot streams now (X30: visible or thermal).
  final String camera;

  /// The X30's camera recorder (raw thermal, video, acoustic); null without one.
  final RecorderStatus? recorder;

  /// The X30's substation inspection (thermal and partial discharge at the stop points).
  final SubstationStatus? substation;

  /// Where the pan-tilt-zoom camera points; null without one.
  final PtzStatus? ptz;

  /// The map's layers as the robot has them now (`lidar`, `map`, `field`: [Layers]), by name;
  /// empty from a robot that does not say (an older bridge).
  final Map<String, LayerStatus> layers;

  /// The path controllers the robot offers now; null when the state does not list them (the
  /// welcome's stand).
  final List<String>? controllers;

  /// The path controller that drives the routes now; null when the state does not say.
  final String? controller;

  /// NeuPAN's figures while it drives the routes; null otherwise.
  final NeupanStatus? neupan;

  /// Path shift: how far the standard controller has the robot beside its route to pass an
  /// obstacle; null from a robot that does not say (an older bridge).
  final PathShift? pathShift;

  /// This state with [siteTags] as the site's tags: the last `tags` of the session, kept through
  /// the states that do not carry them. Everything else as this state says it.
  RobotState withSiteTags(List<SiteTag>? siteTags) => RobotState(
    seq: seq,
    pose: pose,
    mode: mode,
    nav: nav,
    navMessage: navMessage,
    mission: mission,
    localization: localization,
    recording: recording,
    battery: battery,
    driverLevel: driverLevel,
    driverMessage: driverMessage,
    cmd: cmd,
    healthOk: healthOk,
    healthIssues: healthIssues,
    estop: estop,
    field: field,
    speedScale: speedScale,
    docking: docking,
    dockPatrol: dockPatrol,
    site: site,
    mapping: mapping,
    tags: tags,
    siteTags: siteTags,
    tagsSeen: tagsSeen,
    inspection: inspection,
    people: people,
    load: load,
    speed: speed,
    trip: trip,
    net: net,
    camera: camera,
    recorder: recorder,
    substation: substation,
    ptz: ptz,
    layers: layers,
    controllers: controllers,
    controller: controller,
    neupan: neupan,
    pathShift: pathShift,
  );

  bool get remote => mode == 'remote';

  /// The robot's own docking or charging program has the robot (`docking.state` program or
  /// undocking): no drive command, mode change or motion goes out; STOP aborts it.
  bool get dockLocked => docking?.locks ?? false;

  /// A patrol from the dock runs now (an ended one is only the last, kept until the next).
  bool get dockPatrolRunning => dockPatrol?.running ?? false;
  bool get localized => localization.isNotEmpty && localization != 'none';

  /// Where map->odom comes from: none, start (identity at the start pose), tag, pose (RViz), other.
  String get localizationKind {
    if (!localized) return 'none';
    if (localization.startsWith('apriltag') || localization.startsWith('tag:')) return 'tag';
    if (localization.startsWith('start') || localization.startsWith('origin')) return 'start';
    if (localization.contains('Pose Estimate')) return 'pose';
    return 'other';
  }

  /// The tag frame of a tag localization ('base_map' from 'apriltag "base_map" (auto start)',
  /// 'gate' from the X30's 'tag:gate').
  String? get localizationTag => localization.startsWith('tag:')
      ? localization.substring(4)
      : RegExp(r'"([^"]+)"').firstMatch(localization)?.group(1);

  /// The name of the site's tag the robot is localized from: the frame of [localizationTag]
  /// looked up in [siteTags] (`tag:tag36h11:5`: "Lobby door"); null when it is no tag of the site.
  String? get localizationTagName {
    if (localizationKind != 'tag') return null;
    final frame = localizationTag;
    if (frame == null) return null;
    return siteTags?.where((tag) => tag.frame == frame).firstOrNull?.name;
  }

  bool get navPaused => nav == 'PAUSED';
  bool get navActive => !const {'NAV_INACTIVE', 'NO_PATH', 'PAUSED'}.contains(nav);
}
