import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../robots/robot_actions.dart';
import '../../robots/robots.dart';

/// What the connected robot offers: its model, its cameras and its own actions.
class RobotOffer {
  RobotOffer(this.s);

  final Services s;

  TeleopClient get client => s.client;

  /// This robot's model (assets/robots.json): the one it names, else the one connected to.
  RobotProfile get profile => robotByKind(client.welcome?.robot ?? '') ?? s.settings.robot;

  /// Its cameras: the robot's own list when it sends one (labelled from the profile), else the
  /// profile's.
  List<RobotCamera> get cameras {
    final known = profile.cameras;
    final offered = client.welcome?.cameras ?? const <String>[];
    if (offered.isEmpty) return known;
    return [
      for (final id in offered)
        known.where((c) => c.id == id).firstOrNull ?? RobotCamera(id, id, id),
    ];
  }

  /// The camera shown: the one asked for, else the first.
  RobotCamera? get camera {
    final cameras = this.cameras;
    if (cameras.isEmpty) return null;
    return cameras.where((c) => c.id == client.cameraName).firstOrNull ?? cameras.first;
  }

  /// The robot's own commands it offers (all of the profile's when it does not say).
  bool offers(String name) {
    final offered = client.welcome?.robotCommands ?? const <String>[];
    return offered.isEmpty || offered.contains(name);
  }

  /// The four on the rail; dock and undock never (they leave navigation mode).
  List<RobotAction> get basicActions => [
    for (final ref in profile.basic)
      if (offers(ref.name) && !_offRail(ref.name)) actionOf(ref),
  ];

  static bool _offRail(String name) => leavesNavigation.contains(name);

  /// The rest, in their groups; what the robot offers beyond its profile goes to "other".
  List<(String, List<RobotAction>)> get moreActions {
    final profile = this.profile;
    final listed = {
      for (final ref in profile.basic)
        if (!_offRail(ref.name)) ref.name,
      for (final group in profile.more)
        for (final ref in group.items) ref.name,
    };
    final groups = <(String, List<RobotAction>)>[
      for (final group in profile.more)
        (
          group.id,
          [
            for (final ref in group.items)
              if (offers(ref.name)) actionOf(ref),
          ],
        ),
    ];
    final others = [
      for (final name in client.welcome?.robotCommands ?? const <String>[])
        if (!listed.contains(name)) robotAction(name),
    ];
    return [
      for (final group in groups)
        if (group.$2.isNotEmpty) group,
      if (others.isNotEmpty) ('other', others),
    ];
  }

  RobotAction actionOf(ActionRef ref) {
    final known = robotAction(ref.name);
    if (ref.labelId == null && ref.labelEn == null && ref.confirm == null) return known;
    return RobotAction(
      ref.name,
      known.icon,
      ref.labelId ?? ref.labelEn ?? known.labelId,
      ref.labelEn ?? ref.labelId ?? known.labelEn,
      confirm: ref.confirm ?? known.confirm,
      gait: known.gait,
    );
  }
}
