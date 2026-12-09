/// The robot's refusals of the site commands (docs/protocol-v2.md, "Sites") in the handheld's own
/// words: the busy rule, a site that is not the active one, a missing site manager, ...; and the
/// refusal of a start while a patrol from the dock runs.
library;

/// Looks up interface text: a key and the values of its `{name}` places.
typedef Words = String Function(String key, [Map<String, Object> args]);

/// Refusals the robot says word for word, by their key.
const _exact = {
  'a route is running: stop it first': 'site_busy_route',
  'a route is being recorded: stop the recording first': 'site_busy_recording',
  'the robot is docking: wait for it or stop docking first': 'site_busy_docking',
  'a site change is running: wait for it': 'site_busy_change',
  'tags are being recorded: wait for record_tags': 'site_busy_tags',
  'a dock patrol is running: nav_stop ends it': 'site_busy_dock_patrol',
  'no site status: the site manager does not run': 'no_site_manager',
  'not mapping: start mapping first': 'not_mapping',
  'no control status': 'control_status_missing',
  'control status stale': 'control_status_stale',
  'site must be a site name: a-z 0-9 _ -, 1-48, starting with a-z or 0-9': 'site_name_invalid',
  'to must be a site name: a-z 0-9 _ -, 1-48, starting with a-z or 0-9': 'site_name_invalid',
};

/// A site's name and a ROS service's (`site/load`), as the refusals carry them.
const _site = '([a-z0-9][a-z0-9_-]{0,47})';
const _service = r'([a-z0-9_]+(?:/[a-z0-9_]+)+)';

/// Refusals that name a site or a service: the pattern, the key, and the place its first group
/// fills (none for the charge task's state).
final _named = <(RegExp, String, String?)>[
  (RegExp(r"^the robot's charge task runs \(.+\)$"), 'site_busy_docking', null),
  (RegExp('^mapping $_site: stop mapping first\$'), 'site_busy_mapping', 'site'),
  (
    RegExp('^$_site is not the active site: load it first, or map it again from the start\$'),
    'site_not_active_map',
    'site',
  ),
  (RegExp('^$_site is not the active site: load it first\$'), 'site_not_active', 'site'),
  (
    RegExp('^the loaded route is not of $_site: load one of its routes first\$'),
    'route_not_of_site',
    'site',
  ),
  (RegExp('^$_site is the active site: load another site first\$'), 'site_is_active', 'site'),
  (RegExp('^$_site already has that name\$'), 'site_same_name', 'site'),
  (RegExp('^$_site already exists\$'), 'site_exists', 'site'),
  (RegExp('^no site $_site\$'), 'site_missing', 'site'),
  (RegExp('^$_site could not be renamed\$'), 'site_rename_failed', 'site'),
  (RegExp('^$_site could not be deleted\$'), 'site_delete_failed', 'site'),
  (RegExp('^$_service is not available\$'), 'service_unavailable', 'service'),
  (RegExp('^$_service did not answer\$'), 'service_no_answer', 'service'),
];

/// [message], a refusal of the robot, in the words of [t] when it is one the handheld knows;
/// else as the robot said it.
String refusalText(Words t, String message) {
  final exact = _exact[message];
  if (exact != null) return t(exact);
  for (final (pattern, key, place) in _named) {
    final match = pattern.firstMatch(message);
    if (match != null) return t(key, {?place: match.group(1)!});
  }
  return message;
}
