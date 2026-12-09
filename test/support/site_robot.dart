import 'dart:async';

import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/messages.dart';

import 'loop_robot.dart';

/// The commands of a bridge with sites: the site commands, the route commands and the patrol's.
const siteCommands = [
  'list_sites',
  'load_site',
  'mapping_start',
  'mapping_save',
  'mapping_stop',
  'rename_site',
  'delete_site',
  'list_routes',
  'route_info',
  'load_route',
  'delete_route',
  'rename_route',
  'mark_dock',
  'localize',
  'record_tags',
  'record_start',
  'nav_start',
  'nav_pause',
  'nav_stop',
];

/// A robot whose inspection and person detection run, with two models and two finding types
/// (a built-in one reported, another only watched), as the patrol page asks for them.
SiteRobot patrolRobot() {
  final robot = SiteRobot()
    ..offer(['inspection_set', 'inspection_models', 'inspection_categories', 'people_set'])
    ..answers['inspection_models'] = SiteRobot.ok('', [
      {'name': 'qwen3-vl:2b-instruct', 'installed': true, 'active': true},
      {'name': 'moondream:latest', 'installed': true, 'active': false},
    ])
    ..answers['inspection_categories'] = SiteRobot.ok('', [
      {'name': 'trash', 'desc': 'loose items', 'report': true, 'builtin': true},
      {'name': 'stain', 'desc': 'a dry mark', 'report': false, 'builtin': true},
    ]);
  robot.push({
    'inspection': {
      'on': true,
      'state': 'running',
      'model': 'qwen3-vl:2b-instruct',
      'interval': 0,
      'count': 12,
      'reports': 1,
      'last': {'cat': 'trash', 'reported': true, 'ms': 1800, 'age': 3},
    },
    'people': {'on': true, 'state': 'running', 'count': 3, 'ms': 80, 'backend': 'onnxruntime-cpu'},
  });
  return robot;
}

/// A robot with sites, without a network: it keeps its sites and their routes, answers the site
/// commands as the Dharma bridge does (docs/protocol-v2.md, "Sites") and remembers what it was
/// asked. A test sets a canned answer per command ([answers], or per command and site as
/// `'<command> <site>'`), holds a command back until it releases it ([hold]), and sends the
/// robot's state ([push]).
class SiteRobot extends CommandClient {
  SiteRobot({Map<String, List<String>>? routes, this.active = 'mall_a', Set<String>? unmapped})
    : routes =
          routes ??
          {
            'mall_a': ['2026-10-15_09-30-12.csv', 'lobby_loop.csv'],
            'mall_b': ['gate.csv'],
            'mall_c': [],
          },
      unmapped = unmapped ?? {'mall_c'};

  /// The sites and their route files; a site without routes has an empty list.
  final Map<String, List<String>> routes;

  /// The active site ('' for none).
  String active;

  /// Sites without a map.
  final Set<String> unmapped;

  /// The site being mapped, or null.
  String? mapping;

  /// Answers set by the test: by command, or by command and site (`'load_site mall_b'`).
  final answers = <String, CommandResult>{};

  /// The timeout each command was last asked with (null: the client's own).
  final timeouts = <String, Duration?>{};

  /// Commands held back: their answer waits until the test completes the completer.
  final _held = <String, Completer<CommandResult>>{};

  /// What the robot asked for, by name only.
  Iterable<String> get names => asked.map((command) => command.$1);

  /// The arguments of the last [name] asked for; null when it was not.
  Map<String, Object?>? last(String name) {
    for (final command in asked.reversed) {
      if (command.$1 == name) return command.$2;
    }
    return null;
  }

  /// How often [name] was asked for.
  int count(String name) => names.where((asked) => asked == name).length;

  /// The session's welcome: [commands], connected.
  void offer(List<String> commands) {
    welcome = Welcome.fromJson({'commands': commands});
    status = LinkStatus.connected;
  }

  /// What the mapper said so far (`scans`, `rejected`, `area`), sent with [mapping].
  Map<String, Object?> figures = const {};

  /// The state's fields a test set: they stay in every state the robot sends after.
  final _fields = <String, Object?>{'localization': 'start (identity)'};

  /// The robot sends its state: the fields of [json] from now on, with the active site and the
  /// mapping (set those with [active], [mapping] and [figures]).
  void push([Map<String, Object?> json = const {}]) {
    _fields.addAll(json);
    state = RobotState.fromJson({
      ..._fields,
      'seq': state.seq + 1,
      'site': active,
      if (mapping case final site?) 'mapping': {'site': site, ...figures},
    });
    notifyListeners();
  }

  /// Holds [name] back; complete the completer to answer it.
  Completer<CommandResult> hold(String name) => _held[name] = Completer<CommandResult>();

  static CommandResult ok(String message, [Object? data]) =>
      CommandResult(true, message, data, true);
  static CommandResult refused(String message) => CommandResult(false, message, null, true);

  @override
  Future<CommandResult> command(
    String name, [
    Map<String, Object?> args = const {},
    Duration? timeout,
  ]) async {
    asked.add((name, args));
    timeouts[name] = timeout;
    final held = _held.remove(name);
    if (held != null) return held.future;
    final site = args['site'] is String ? args['site'] as String : null;
    final canned = answers['$name $site'] ?? answers[name];
    if (canned != null) return canned;
    return _answer(name, args, site);
  }

  CommandResult _answer(String name, Map<String, Object?> args, String? site) {
    const writers = {'load_route', 'delete_route', 'rename_route'};
    if (writers.contains(name) && site != null && site != active) {
      return refused('$site is not the active site: load it first');
    }
    switch (name) {
      case 'list_sites':
        final names = routes.keys.toList()..sort();
        return ok('${names.length} sites', [
          for (final name in names)
            {
              'site': name,
              'active': name == active,
              'map': !unmapped.contains(name),
              if (!unmapped.contains(name)) 'mapped': 1765262400.0,
              'routes': routes[name]!.length,
              'dock': name == 'mall_a',
            },
        ]);
      case 'list_routes':
        final which = site ?? active;
        final files = routes[which];
        if (files == null) return refused('no site $which');
        return ok(site == null ? '' : '${files.length} routes in $which', [
          for (final file in files) {'file': file},
        ]);
      case 'route_info':
        return ok('', {
          'points': [
            [0.0, 0.0, 0.0],
            [4.0, 0.0, 0.0],
            [4.0, 3.0, 10.0],
          ],
        });
      case 'load_site':
        if (site == null || !routes.containsKey(site)) return refused('no site $site');
        final origin = args['origin'] == true;
        if (site == active) {
          return origin
              ? ok('$site localized at its start point', {'site': site, 'localized': true})
              : ok('$site is already the active site', {'site': site, 'localized': false});
        }
        active = site;
        push();
        return ok(origin ? 'loaded $site, localized at its start point' : 'loaded $site', {
          'site': site,
          'localized': origin,
        });
      case 'mapping_start':
        if (site == null) return refused('no site');
        routes.putIfAbsent(site, () => []);
        if (args['reset'] == true) routes[site]!.clear();
        active = site;
        mapping = site;
        push();
        return ok('mapping $site', {'site': site});
      case 'mapping_save':
        if (mapping == null) return refused('not mapping: start mapping first');
        unmapped.remove(mapping);
        return ok('map of $mapping saved', {'site': mapping});
      case 'mapping_stop':
        final was = mapping;
        if (was == null) return ok('not mapping', {'site': '', 'saved': false});
        final save = args['save'] == true;
        if (save) unmapped.remove(was);
        mapping = null;
        push();
        return ok(save ? 'map of $was saved, mapping stopped' : 'mapping stopped', {
          'site': was,
          'saved': save,
        });
      case 'rename_site':
        final to = args['to']! as String;
        if (site == active) return refused('$site is the active site: load another site first');
        if (routes.containsKey(to)) return refused('$to already exists');
        routes[to] = routes.remove(site)!;
        return ok('renamed $site to $to', {'site': to});
      case 'delete_site':
        if (site == active) return refused('$site is the active site: load another site first');
        routes.remove(site);
        return ok('deleted $site', {'site': site});
      case 'delete_route':
        routes[active]!.remove(args['file']);
        return ok('deleted ${args['file']}');
      case 'rename_route':
        final file = args['file']! as String;
        final list = routes[active]!;
        final renamed = '${args['to']}.csv';
        list[list.indexOf(file)] = renamed;
        return ok('renamed $file to $renamed', {'file': renamed});
    }
    return ok('ok');
  }

  /// The robot's answer as the sites page's commands get it: [command] with its arguments.
  Future<CommandResult> run(
    String name, {
    Map<String, Object?> args = const {},
    String? label,
    bool quiet = false,
    Duration? timeout,
  }) => command(name, args, timeout);
}
