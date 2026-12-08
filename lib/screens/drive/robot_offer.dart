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

  /// The profile's basic actions it offers, but no gait (they have a menu of their own) and
  /// neither dock nor undock (they leave navigation mode).
  List<RobotAction> get basicActions => [
    for (final ref in profile.basic)
      if (offers(ref.name) && !_offRail(ref.name)) actionOf(ref),
  ].where((action) => action.gait == null).toList();

  /// The ones on the rail: four, or three beside the gait menu.
  List<RobotAction> get railActions => basicActions.take(gaits.isEmpty ? 4 : 3).toList();

  /// Its gaits and speed gears, in the profile's order and then the robot's own: one menu of
  /// their own, apart from the actions. The robot's own include every command named like a gait
  /// (`*_gait`, `gait_*`), one the app does not know too ([robotAction]).
  List<RobotAction> get gaits {
    final seen = <String>{};
    return [
      for (final ref in profile.basic) ?_offered(ref),
      for (final group in profile.more)
        for (final ref in group.items) ?_offered(ref),
      for (final name in client.welcome?.robotCommands ?? const <String>[]) robotAction(name),
    ].where((action) => action.gait != null && seen.add(action.name)).toList();
  }

  RobotAction? _offered(ActionRef ref) => offers(ref.name) ? actionOf(ref) : null;

  static bool _offRail(String name) => leavesNavigation.contains(name);

  /// The rest, in their groups, without the gaits; what the robot offers beyond its profile goes
  /// to "other". When the robot offers Dharma's docking (`dock_start`), its own charging commands
  /// (the group "charge") are the advanced way: the group "advanced".
  List<(String, List<RobotAction>)> get moreActions {
    final profile = this.profile;
    final listed = {
      for (final ref in profile.basic)
        if (!_offRail(ref.name)) ref.name,
      for (final group in profile.more)
        for (final ref in group.items) ref.name,
    };
    final docking = client.welcome?.has('dock_start') ?? false;
    final groups = <(String, List<RobotAction>)>[
      for (final group in profile.more)
        (
          docking && group.id == 'charge' ? 'advanced' : group.id,
          [
            for (final ref in group.items)
              if (offers(ref.name)) actionOf(ref),
          ].where((action) => action.gait == null).toList(),
        ),
    ];
    final others = [
      for (final name in client.welcome?.robotCommands ?? const <String>[])
        if (!listed.contains(name)) robotAction(name),
    ].where((action) => action.gait == null).toList();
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
