import 'controller.dart';

/// A view the robot streams: what the app asks for (`camera_name`) and what it is called.
class RobotCamera {
  const RobotCamera(
    this.id,
    this.labelId,
    this.labelEn, {
    this.panorama = false,
    this.ptz = false,
    this.depth = false,
    this.thermal = false,
    this.dual = false,
  });

  final String id;
  final String labelId;
  final String labelEn;

  /// A 360 view: drawn wide, whole.
  final bool panorama;

  /// A pan-tilt-zoom camera: its controls show over it.
  final bool ptz;

  /// A depth camera (RealSense).
  final bool depth;

  /// A thermal view.
  final bool thermal;

  /// Two pictures side by side in one frame: the PTZ camera's visible (left) and thermal
  /// (right).
  final bool dual;

  String label(String language) => language == 'id' ? labelId : labelEn;
}

/// A command of the robot's own (stand up, a gait, ...), with its label when the app does not
/// know it already.
class ActionRef {
  const ActionRef(this.name, {this.labelId, this.labelEn, this.confirm});

  final String name;
  final String? labelId;
  final String? labelEn;
  final bool? confirm;
}

/// A titled group of actions behind "More".
class ActionGroup {
  const ActionGroup(this.id, this.items);

  /// gait, posture, tricks, system, other, or a name of its own.
  final String id;
  final List<ActionRef> items;
}

/// One robot model: what it is called, where it listens, its cameras and its actions
/// (assets/robots.json).
class RobotProfile {
  const RobotProfile({
    required this.id,
    required this.name,
    required this.maker,
    required this.host,
    this.recommended,
    this.note = '',
    this.cameras = const [],
    this.basic = const [],
    this.more = const [],
  });

  factory RobotProfile.fromJson(Map<String, dynamic> json) {
    String str(Object? v, [String fallback = '']) => v is String ? v : fallback;
    ActionRef action(Object? v) {
      if (v is Map) {
        return ActionRef(
          str(v['name']),
          labelId: v['id'] is String ? v['id'] as String : null,
          labelEn: v['en'] is String ? v['en'] as String : null,
          confirm: v['confirm'] is bool ? v['confirm'] as bool : null,
        );
      }
      return ActionRef(str(v));
    }

    final actions = json['actions'] is Map ? json['actions'] as Map : const {};
    final controller = str(json['controller']);
    return RobotProfile(
      id: str(json['id']),
      name: str(json['name'], str(json['id'])),
      maker: str(json['maker']),
      host: str(json['host']),
      recommended: Controller.values.where((c) => c.name == controller).firstOrNull,
      note: str(json['note']),
      cameras: [
        if (json['cameras'] is List)
          for (final c in json['cameras'] as List)
            if (c is Map && c['id'] is String)
              RobotCamera(
                c['id'] as String,
                c['label'] is Map
                    ? str((c['label'] as Map)['id'], c['id'] as String)
                    : c['id'] as String,
                c['label'] is Map
                    ? str((c['label'] as Map)['en'], c['id'] as String)
                    : c['id'] as String,
                panorama: c['panorama'] == true,
                ptz: c['ptz'] == true,
                depth: c['depth'] == true,
                thermal: c['thermal'] == true,
                dual: c['dual'] == true,
              ),
      ],
      basic: [
        if (actions['basic'] is List)
          for (final v in actions['basic'] as List) action(v),
      ].where((a) => a.name.isNotEmpty).toList(),
      more: [
        if (actions['more'] is List)
          for (final g in actions['more'] as List)
            if (g is Map && g['items'] is List)
              ActionGroup(str(g['group'], 'other'), [
                for (final v in g['items'] as List) action(v),
              ]),
      ],
    );
  }

  /// Stable key: the settings and the dummy robot (`--robot <id>`) use it.
  final String id;
  final String name;
  final String maker;

  /// Default address of its teleop receiver (port from the settings, 9870).
  final String host;

  /// The controller usually paired with it; null: any of them.
  final Controller? recommended;

  /// What runs on it.
  final String note;

  /// The views it streams, the first by default.
  final List<RobotCamera> cameras;

  /// Its actions on the right rail at once, and the rest behind "More".
  final List<ActionRef> basic;
  final List<ActionGroup> more;

  /// It has a pan-tilt-zoom camera.
  bool get hasPtz => cameras.any((c) => c.ptz);

  /// Its picture: drop a PNG (transparent background, ~800 px wide) at this path and rebuild.
  /// Without it a plain quadruped is drawn.
  String get image => 'assets/images/robots/$id.png';
}
