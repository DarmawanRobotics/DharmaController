import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import 'route_words.dart';

/// What is picked on the sites page: a site, or a route of a site.
sealed class Selection {
  const Selection(this.site);

  /// The site picked, or the one the route belongs to.
  final String site;
}

/// A site is picked.
final class SiteSel extends Selection {
  const SiteSel(super.site);

  @override
  bool operator ==(Object other) => other is SiteSel && other.site == site;

  @override
  int get hashCode => Object.hash(SiteSel, site);
}

/// A route of [site] is picked, by its file.
final class RouteSel extends Selection {
  const RouteSel(super.site, this.file);

  final String file;

  @override
  bool operator ==(Object other) => other is RouteSel && other.site == site && other.file == file;

  @override
  int get hashCode => Object.hash(RouteSel, site, file);
}

/// The robot's sites and their routes as the sites page shows them, asked for with the page's
/// quiet commands: `list_sites`, the active site's routes (`list_routes {}`), another site's when
/// it is opened (`list_routes {site}`, once per visit), a route's points (`route_info`). Which
/// sites are open and what is picked.
class SitesBook extends ChangeNotifier {
  SitesBook({required this.onRun, required this.label, required this.offers});

  final RunCommand onRun;

  /// What the commands are called on the screen under the page (its busy marks, its toasts).
  final String label;

  /// The robot offers a command (`route_info`).
  final bool Function(String command) offers;

  /// The sites, by name; null until the robot listed them, or after the list failed.
  List<SiteInfo>? get sites => _sites;
  List<SiteInfo>? _sites;

  /// The robot's words when the list failed (maybe empty); null while it did not.
  String? get error => _error;
  String? _error;

  /// Nothing to show yet: the first list is under way.
  bool get loading => _sites == null && _error == null;

  /// The routes of each site asked for, newest first.
  final routes = <String, List<RouteInfo>>{};

  /// The robot's words when a site's routes could not be listed.
  final routeErrors = <String, String>{};

  /// The sites shown open, their routes under them; the active one opens by itself.
  final expanded = <String>{};

  /// Sites whose routes were asked for since the page opened or listed everything again.
  final _asked = <String>{};

  /// Routes being described (`route_info`), as `site/file`.
  final _describing = <String>{};

  Selection? get selection => _selection;
  Selection? _selection;

  /// Counts the lists: an answer to an older one is dropped.
  int _generation = 0;
  bool _disposed = false;

  /// The active site's name; null when none is (or before the list).
  String? get active => _sites?.where((site) => site.active).firstOrNull?.site;

  /// The site called [name], or null.
  SiteInfo? site(String name) => _sites?.where((site) => site.site == name).firstOrNull;

  /// The sites as the page lists them: the active one first, the others by name.
  List<SiteInfo> get ordered {
    final all = _sites ?? const <SiteInfo>[];
    return [...all.where((site) => site.active), ...all.where((site) => !site.active)];
  }

  /// The route picked, when its site's routes are known.
  RouteInfo? get pickedRoute {
    final pick = _selection;
    if (pick is! RouteSel) return null;
    return routes[pick.site]?.where((route) => route.file == pick.file).firstOrNull;
  }

  /// The robot is being asked for the points of [file] of [site].
  bool describing(String site, String file) => _describing.contains('$site/$file');

  /// The routes of [site] are being asked for.
  bool listing(String site) => _asked.contains(site) && !routes.containsKey(site);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Lists the sites again, then the routes of the active site and of every open one. The list
  /// shown stays until the new one is in.
  Future<void> refresh() async {
    final generation = ++_generation;
    _asked.clear();
    if (_error != null) {
      _error = null;
      _changed(); // the spinner instead of the failure
    }
    final result = await onRun('list_sites', label: label, quiet: true);
    if (_disposed || generation != _generation) return;
    if (!result.ok) {
      _sites = null;
      _error = result.message;
      routes.clear();
      _changed();
      return;
    }
    final data = result.data;
    _sites = [
      if (data is List)
        for (final entry in data) ?SiteInfo.fromJson(entry),
    ]..sort((a, b) => a.site.compareTo(b.site));
    final active = this.active;
    if (active != null) expanded.add(active);
    expanded.removeWhere((name) => site(name) == null);
    // what another visit listed is asked for again: only open sites keep their routes shown
    routes.removeWhere((name, _) => !expanded.contains(name));
    routeErrors.clear();
    _fix();
    _changed();
    await Future.wait([for (final name in expanded.toList()) _list(name, generation)]);
  }

  /// Opens or closes [name]; opened for the first time in this visit, its routes are asked for.
  void toggle(String name) {
    if (!expanded.remove(name)) {
      expanded.add(name);
      unawaited(_list(name, _generation));
    }
    _changed();
  }

  /// Picks [pick] (nothing when null: the active site is picked then); a route picked is
  /// described when its points are not known.
  void select(Selection? pick) {
    _selection = pick;
    _fix();
    _changed();
    final picked = _selection;
    if (picked is RouteSel) unawaited(describe(picked));
  }

  /// Picks the route of [site] at [index] (the one after a deleted one), else the site.
  void pickNear(String site, int index) {
    final list = routes[site] ?? const <RouteInfo>[];
    select(
      list.isEmpty ? SiteSel(site) : RouteSel(site, list[index.clamp(0, list.length - 1)].file),
    );
  }

  /// Asks the robot for the routes of [name]: the active site's as every robot lists them, another
  /// site's with its name.
  Future<void> _list(String name, int generation) async {
    if (!_asked.add(name)) return;
    _changed();
    final own = name == active;
    final result = await onRun(
      'list_routes',
      args: own ? const {} : {'site': name},
      label: label,
      quiet: true,
    );
    if (_disposed || generation != _generation) return;
    if (!result.ok) {
      _asked.remove(name); // opened again, it is asked again
      routes.remove(name);
      routeErrors[name] = result.message;
      _fix();
      _changed();
      return;
    }
    routeErrors.remove(name);
    final data = result.data;
    routes[name] = newestFirst([
      if (data is List)
        for (final entry in data) ?RouteInfo.fromJson(entry),
    ]);
    _fix();
    _changed();
    final pick = _selection;
    if (pick is RouteSel && pick.site == name) unawaited(describe(pick));
  }

  /// Asks the robot for the points of the route [pick] when the list did not carry them: with
  /// the site's name when it is not the active one.
  Future<void> describe(RouteSel pick) async {
    final route = routes[pick.site]?.where((r) => r.file == pick.file).firstOrNull;
    final key = '${pick.site}/${pick.file}';
    if (route == null || route.points != null || _describing.contains(key)) return;
    if (!offers('route_info')) return;
    _describing.add(key);
    _changed();
    final result = await onRun(
      'route_info',
      args: {'file': route.file, if (pick.site != active) 'site': pick.site},
      label: label,
      quiet: true,
    );
    _describing.remove(key);
    if (_disposed) return;
    final data = result.data;
    final info = result.ok && data is Map
        ? RouteInfo.fromJson({...data, 'file': route.file})
        : null;
    final points = info?.points;
    final list = routes[pick.site];
    final i = list?.indexWhere((r) => r.file == route.file) ?? -1;
    if (points != null && i >= 0) list![i] = list[i].withPoints(points, created: info!.created);
    _changed();
  }

  /// Keeps the pick on something listed: a route gone picks its site, and so does a route whose
  /// site's routes are not shown and not being asked for (the site closed, or its list failed);
  /// a site gone (or nothing) picks the active site, else the first.
  void _fix() {
    final sites = _sites;
    if (sites == null) return;
    final pick = _selection;
    if (pick != null && site(pick.site) == null) {
      _selection = null;
    } else if (pick is RouteSel) {
      final list = routes[pick.site];
      final gone = list == null
          ? routeErrors.containsKey(pick.site) || !expanded.contains(pick.site)
          : !list.any((route) => route.file == pick.file);
      if (gone) _selection = SiteSel(pick.site);
    }
    if (_selection == null) {
      final first = active ?? sites.firstOrNull?.site;
      _selection = first == null ? null : SiteSel(first);
    }
  }
}
