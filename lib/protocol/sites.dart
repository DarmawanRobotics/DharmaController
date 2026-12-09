import 'json_fields.dart';
import 'robot_state.dart';

/// A site's name as the robot keeps it: 1-48 of a-z, 0-9, `_` and `-`, a letter or a digit
/// first (the rule of a route's name, without `.csv`).
final siteNameRule = RegExp(r'^[a-z0-9][a-z0-9_-]{0,47}$');

/// What is typed as a site's name, as the robot would keep it: trimmed, lowercase, a space
/// becomes `_`. Whether it keeps the rule is [siteNameRule]'s matter.
String normalizeSiteName(String text) => text.trim().toLowerCase().replaceAll(' ', '_');

/// Navigation states in which a route is running: a site change, a mapping, a site rename or
/// delete waits until it ends. OFF_PATH, GOAL_REACHED, FAILED, NO_PATH and an inactive follower
/// run no route.
const _routeRunning = {'JOINING', 'FOLLOWING', 'APPROACHING', 'DWELLING', 'PAUSED', 'BLOCKED'};

/// A route is running in navigation state [nav].
bool routeRunning(String nav) => _routeRunning.contains(nav);

/// Why the robot would refuse to change sites now, as the l10n key of the reason, or null: the
/// robot's busy rule as the handheld sees it in the state, only to grey out the buttons and say
/// why. The robot decides; its own refusal is what counts. A patrol from the dock comes first:
/// its route and its docking are parts of it, and ending it is what frees the robot.
String? siteBusyKey(RobotState state) {
  if (state.dockPatrolRunning) return 'site_busy_dock_patrol';
  if (routeRunning(state.nav)) return 'site_busy_route';
  if (state.recording) return 'site_busy_recording';
  final docking = state.docking?.state ?? 'idle';
  if (docking != 'idle' && docking != 'failed') return 'site_busy_docking';
  if (state.mapping != null) return 'site_busy_mapping';
  return null;
}

/// One site (one place the robot works, a mall) as `list_sites` lists it.
class SiteInfo {
  const SiteInfo({
    required this.site,
    this.active = false,
    this.map = false,
    this.mapped,
    this.routes = 0,
    this.dock = false,
  });

  /// Null unless [json] is an object whose `site` keeps the name rule.
  static SiteInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final site = json['site'];
    if (site is! String || !siteNameRule.hasMatch(site)) return null;
    final map = json['map'] == true;
    final mapped = asNum(json['mapped']);
    final routes = asNum(json['routes']);
    return SiteInfo(
      site: site,
      active: json['active'] == true,
      map: map,
      mapped: map && mapped != null && mapped > 0
          ? DateTime.fromMillisecondsSinceEpoch((mapped * 1000).round())
          : null,
      routes: routes == null || routes < 0 ? 0 : routes.round(),
      dock: json['dock'] == true,
    );
  }

  /// Its name: the folder the robot keeps it in.
  final String site;

  /// The robot works in it now: its routes are the ones recorded, listed and loaded.
  final bool active;

  /// It has a map.
  final bool map;

  /// When its map was saved last; null without a map.
  final DateTime? mapped;

  /// How many routes it has.
  final int routes;

  /// It has a charging point.
  final bool dock;
}

/// The mapping under way (`state.mapping`): the site being mapped and, once the mapper said, how
/// much it took in.
class MappingState {
  const MappingState({required this.site, this.scans, this.rejected, this.area});

  /// Null unless [json] is an object with a `site` name.
  static MappingState? fromJson(Object? json) {
    if (json is! Map) return null;
    final site = json['site'];
    if (site is! String) return null;
    final scans = asNum(json['scans']);
    final rejected = asNum(json['rejected']);
    return MappingState(
      site: site,
      scans: scans?.round(),
      rejected: rejected?.round(),
      area: asNum(json['area']),
    );
  }

  final String site;

  /// Scans the mapper took in, and those it refused; null until the mapper said.
  final int? scans;
  final int? rejected;

  /// The area mapped so far, m²; null until the mapper said.
  final double? area;

  /// The mapper has said how far it is.
  bool get heard => scans != null || area != null;
}
