import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/select.dart';
import '../../widgets/toast.dart';
import 'route_words.dart';
import 'site_flows.dart';
import 'sites_book.dart';
import 'widgets/route_detail.dart';
import 'widgets/route_name_dialog.dart';
import 'widgets/route_row.dart';
import 'widgets/site_detail.dart';
import 'widgets/site_list.dart';

/// The routes recorded on the robot, newest first: when each was recorded, how long it is, its
/// stop points and the time it takes, and its shape on a map; load the one picked for the patrol,
/// and rename or delete it when the robot offers that (`rename_route`, `delete_route`). Also the
/// site's charging point: the robot's place now, when the robot offers `mark_dock`.
///
/// When the robot has sites (`list_sites`) the page is "Sites & routes": the routes grouped by
/// site (one per mall), the active site first and open; a site is used, mapped, renamed and
/// deleted here, and the active site's tools (the charging point, the tags, the start point)
/// are in its detail.
class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key, required this.services, required this.onRun, this.onToast});

  final Services services;
  final RunCommand onRun;

  /// Says something on the screen under the page once the page closed (a mapping started).
  final void Function(Toast toast)? onToast;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> with SiteFlows {
  // Without sites: the robot's routes in one list.
  List<RouteInfo>? _routes;
  String? _error;
  int _picked = 0;

  /// With sites (`list_sites`): the sites and their routes; null without.
  SitesBook? _book;

  /// What the page shows of the robot's state, with sites: why a site change would wait, how it
  /// localizes, the site it maps, the active site.
  Selected<(String?, String, String?, String?)>? _live;

  /// The active site the state said last: when it changes, everything is listed again.
  String? _lastSite;

  bool _loading = false;

  /// The picked route is being renamed or deleted.
  bool _changing = false;

  /// The charging point is being set.
  bool _marking = false;

  /// The active site's tools under way (`localize`, `record_tags`).
  final _doing = <String>{};

  /// The message shown over the page (the drive screen's own toasts are under it).
  Toast? _toast;
  Timer? _toastTimer;

  /// Files whose details are being asked for (`route_info`), without sites.
  final _asking = <String>{};

  @override
  SitesBook get book => _book!;

  @override
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);
  String get _language => widget.services.settings.language;
  TeleopClient get _client => widget.services.client;

  bool _offers(String command) => _client.welcome?.has(command) ?? false;

  @override
  void initState() {
    super.initState();
    if (_offers('list_sites')) {
      _book = SitesBook(onRun: widget.onRun, label: t('sites_title'), offers: _offers)
        ..addListener(_rebuild);
      _lastSite = _client.state.site;
      _live = Selected(_client, () {
        final state = _client.state;
        return (siteBusyKey(state), state.localizationKind, state.mapping?.site, state.site);
      })..addListener(_onLive);
    }
    // after the first frame: asking the robot marks the screen below busy, which rebuilds it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final book = _book;
      if (book == null) {
        _fetch();
      } else {
        book.refresh();
      }
    });
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _live?.dispose();
    _book?.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// The robot's state changed what the page shows; a new active site (here, from another
  /// handheld, from the robot itself) lists everything again.
  void _onLive() {
    final site = _live!.value.$4;
    final was = _lastSite;
    _lastSite = site;
    _rebuild();
    if (site != null && was != null && site != was) book.refresh();
  }

  /// Lists the routes; then picks the one in [keep] (a file), else the one at [near], else the
  /// newest.
  Future<void> _fetch({String? keep, int? near}) async {
    setState(() {
      _routes = null;
      _error = null;
    });
    final result = await widget.onRun('list_routes', label: t('routes'), quiet: true);
    if (!mounted) return;
    final data = result.data;
    final routes = newestFirst([
      if (data is List)
        for (final entry in data) ?RouteInfo.fromJson(entry),
    ]);
    final kept = keep == null ? -1 : routes.indexWhere((route) => route.file == keep);
    setState(() {
      _error = result.ok ? null : (result.message.isEmpty ? t('failed') : result.message);
      _routes = routes;
      _picked = kept >= 0
          ? kept
          : (near == null || routes.isEmpty ? 0 : near.clamp(0, routes.length - 1));
    });
    _describe(_picked);
  }

  /// Asks the robot for a route's points when the list did not carry them.
  Future<void> _describe(int index) async {
    final routes = _routes;
    if (routes == null || index >= routes.length) return;
    final route = routes[index];
    if (route.points != null || _asking.contains(route.file)) return;
    if (!_offers('route_info')) return;
    _asking.add(route.file);
    final result = await widget.onRun(
      'route_info',
      args: {'file': route.file},
      label: t('routes'),
      quiet: true,
    );
    _asking.remove(route.file);
    if (!mounted || !result.ok) return;
    final info = RouteInfo.fromJson(
      result.data is Map ? {...result.data! as Map, 'file': route.file} : null,
    );
    final points = info?.points;
    if (points == null) return;
    setState(() {
      final i = _routes!.indexWhere((r) => r.file == route.file);
      if (i >= 0) _routes![i] = route.withPoints(points, created: info!.created);
    });
  }

  void _pick(int index) {
    setState(() => _picked = index);
    _describe(index);
  }

  Future<void> _load(RouteInfo route) async {
    setState(() => _loading = true);
    final result = await widget.onRun(
      'load_route',
      args: {'file': route.file},
      label: t('route_loaded'),
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.ok) {
      Navigator.of(context).pop();
    } else {
      _failed(t('route_load'), result);
    }
  }

  /// Asks first, then has the robot delete [route] (at [index] in its list) and lists the routes
  /// again. The robot keeps the file in its archive, where it can be restored by hand; it refuses
  /// while the route is being recorded or driven.
  Future<void> _delete(RouteInfo route, int index) async {
    if (_changing) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.panel,
        title: Text(
          t('route_delete_title', {'name': routeTitle(route, _language)}),
          style: Txt.title,
        ),
        content: Text(
          t('route_delete_body', {'name': routeTitle(route, _language)}),
          style: Txt.body,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('cancel'))),
          FilledButton(
            key: const ValueKey('route-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Palette.stop,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t('route_delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _changing = true);
    final result = await widget.onRun(
      'delete_route',
      args: {'file': route.file},
      label: t('route_delete'),
      quiet: true,
    );
    if (!mounted) return;
    setState(() => _changing = false);
    if (!result.ok) {
      _failed(t('route_delete'), result);
      return;
    }
    show(Toast(t('route_deleted'), color: Palette.ok, icon: Icons.delete_rounded));
    final book = _book;
    if (book == null) {
      await _fetch(near: index);
      return;
    }
    final site = book.selection?.site;
    await book.refresh();
    if (mounted && site != null) book.pickNear(site, index);
  }

  /// Renames [route]'s file (`rename_route {file, to}`: the robot adds `.csv`), keeps it picked
  /// under its new file and lists the routes again. The robot refuses a name that breaks the rule
  /// or is taken, and a route being recorded or driven.
  Future<void> _rename(RouteInfo route, int index) async {
    if (_changing) return;
    final name = await showDialog<String>(
      context: context,
      // a recorded route's own name (a time) is no start for a new one
      builder: (context) => RouteNameDialog(name: route.recordedName ? '' : route.stem, t: t),
    );
    if (name == null || !mounted) return;
    setState(() => _changing = true);
    final result = await widget.onRun(
      'rename_route',
      args: {'file': route.file, 'to': name},
      label: t('route_rename'),
      quiet: true,
    );
    if (!mounted) return;
    setState(() => _changing = false);
    if (!result.ok) {
      _failed(t('route_rename'), result);
      return;
    }
    show(Toast(t('route_renamed'), color: Palette.ok, icon: Icons.check_circle_rounded));
    // the robot keeps the route under its new file: it stays picked
    final data = result.data;
    final file = data is Map && data['file'] is String ? data['file'] as String : route.file;
    final book = _book;
    if (book == null) {
      await _fetch(keep: file, near: index);
      return;
    }
    final site = book.selection?.site;
    await book.refresh();
    if (mounted && site != null) book.select(RouteSel(site, file));
  }

  /// Asks first, then has the robot keep its place now as the active site's charging point
  /// (`mark_dock`): the driver has parked it just in front of the dock, facing it. The robot
  /// refuses when it is not localized or no site is loaded.
  Future<void> _markDock() async {
    if (_marking) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.panel,
        icon: Icon(Icons.ev_station_rounded, color: Palette.ok, size: 30),
        title: Text(t('mark_dock_title'), style: Txt.title),
        content: SizedBox(width: 420, child: Text(t('mark_dock_body'), style: Txt.body)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('cancel'))),
          FilledButton(
            key: const ValueKey('mark-dock-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t('mark_dock_save')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _marking = true);
    final result = await widget.onRun('mark_dock', label: t('mark_dock'), quiet: true);
    if (!mounted) return;
    setState(() => _marking = false);
    if (!result.ok) {
      _failed(t('mark_dock'), result);
      return;
    }
    final data = result.data;
    String at(Object? value) => value is num ? value.toStringAsFixed(2) : '–';
    show(
      Toast(
        data is Map
            ? t('mark_dock_done_at', {'x': at(data['x']), 'y': at(data['y'])})
            : t('mark_dock_done'),
        color: Palette.ok,
        icon: Icons.ev_station_rounded,
      ),
    );
  }

  /// One of the active site's tools (`localize`, `record_tags`): [label] while it runs and on a
  /// refusal, [done] when it worked.
  Future<void> _tool(String command, String label, String done) async {
    if (_doing.contains(command)) return;
    setState(() => _doing.add(command));
    final result = await widget.onRun(command, label: label, quiet: true);
    if (!mounted) return;
    setState(() => _doing.remove(command));
    if (!result.ok) {
      _failed(label, result);
      return;
    }
    show(Toast(done, color: Palette.ok, icon: Icons.check_circle_rounded));
  }

  @override
  void show(Toast toast) {
    _toastTimer?.cancel();
    setState(() => _toast = toast);
    // a failure or a warning stays long enough to read
    final long = toast.color == Palette.stop || toast.color == Palette.caution;
    _toastTimer = Timer(Duration(milliseconds: long ? 6000 : 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  /// What the robot refused, in its own words (a refusal the app knows, in the app's).
  void _failed(String what, CommandResult result) => show(
    Toast(
      '$what: ${result.message.isEmpty ? t('failed') : widget.services.refusal(result.message)}',
      color: Palette.stop,
      icon: Icons.error_rounded,
    ),
  );

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final book = _book;
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(t(book == null ? 'routes' : 'sites_title'), style: Txt.title),
                  ),
                  // with sites the charging point is the active site's, in its detail
                  if (book == null && _offers('mark_dock'))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: TextButton.icon(
                        key: const ValueKey('mark-dock'),
                        onPressed: _marking ? null : _markDock,
                        icon: _marking
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.ev_station_rounded, size: 18),
                        label: Text(t('mark_dock')),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('routes-refresh'),
                    onPressed: book == null
                        ? (_routes == null ? null : _fetch)
                        : (book.loading ? null : book.refresh),
                    tooltip: t('refresh'),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: book == null ? _routeBody() : _siteBody(book)),
                  Positioned(
                    key: const ValueKey('route-toast'),
                    left: 16,
                    right: 16,
                    top: 0,
                    // a message over a button does not take its tap
                    child: IgnorePointer(
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: _toast == null
                              ? const SizedBox.shrink()
                              : ToastView(key: ValueKey(_toast), toast: _toast!),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Without sites: the routes, the picked one beside them.
  Widget _routeBody() {
    final routes = _routes;
    if (routes == null) {
      return Center(child: CircularProgressIndicator(color: Palette.auto));
    } else if (_error != null) {
      return Center(
        child: Text(_error!, style: Txt.body.copyWith(color: Palette.stop)),
      );
    } else if (routes.isEmpty) {
      return Center(
        child: Text(t('no_routes'), style: Txt.body.copyWith(color: Palette.muted)),
      );
    }
    final route = routes[_picked];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 240,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 16),
            itemCount: routes.length,
            separatorBuilder: (context, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) => RouteRow(
              title: routeTitle(routes[i], _language),
              subtitle: routeSubtitle(routes[i], _language),
              selected: i == _picked,
              onTap: () => _pick(i),
            ),
          ),
        ),
        Expanded(
          child: RouteDetail(
            route: route,
            title: routeTitle(route, _language),
            duration: routeDuration(route, _client.state.speed?.target ?? 0.5),
            asking: _asking.contains(route.file),
            loading: _loading,
            onLoad: () => _load(route),
            onRename: _offers('rename_route') ? () => _rename(route, _picked) : null,
            onDelete: _offers('delete_route') ? () => _delete(route, _picked) : null,
            changing: _changing,
            t: t,
          ),
        ),
      ],
    );
  }

  /// With sites: the sites and their routes, what is picked beside them.
  Widget _siteBody(SitesBook book) {
    final busy = busyText();
    final error = book.error;
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (box.maxWidth * 0.4).clamp(260.0, 380.0),
            child: SiteList(
              book: book,
              language: _language,
              t: t,
              busy: busy,
              mappingSite: _client.state.mapping?.site,
              error: error == null || error.isEmpty ? t('failed') : widget.services.refusal(error),
              onSite: (site) => _onSite(book, site),
              onToggle: book.toggle,
              onRoute: (site, file) => book.select(RouteSel(site, file)),
              onRetry: book.refresh,
              onNew: _offers('mapping_start') && _offers('mapping_stop') ? newSite : null,
              waiting: running != null,
            ),
          ),
          Expanded(child: _pickedPane(book, busy)),
        ],
      ),
    );
  }

  /// A header tapped: picked, and opened when it was not picked; tapped again, it closes.
  void _onSite(SitesBook book, String site) {
    final pick = book.selection;
    if (pick is SiteSel && pick.site == site) {
      book.toggle(site);
      return;
    }
    book.select(SiteSel(site));
    if (!book.expanded.contains(site)) book.toggle(site);
  }

  /// The picked site or route.
  Widget _pickedPane(SitesBook book, String? busy) {
    final pick = book.selection;
    final site = pick == null ? null : book.site(pick.site);
    if (pick == null || site == null) return const SizedBox.shrink();
    if (pick is RouteSel) return _pickedRoute(book, site, busy);
    final state = _client.state;
    // the action under way here: its button spins; another site's action keeps these waiting
    final tool = _marking ? 'mark_dock' : _doing.firstOrNull;
    final what = running != null
        ? (runningSite == site.site ? running : 'other')
        : (site.active ? tool : null);
    return SiteDetail(
      key: ValueKey('site-detail-${site.site}'),
      site: site,
      mapping: state.mapping?.site == site.site,
      language: _language,
      t: t,
      busy: busy,
      running: what,
      runningLine: what == 'use' ? t('site_switching', {'site': site.site}) : null,
      refusal: refusedSite == site.site ? refusal : null,
      actions: site.active
          ? SiteActions(
              // shown, and off: the active site is neither renamed nor deleted
              rename: _offers('rename_site') ? () {} : null,
              delete: _offers('delete_site') ? () {} : null,
              origin: _offers('load_site') && state.localizationKind != 'tag'
                  ? () => setOrigin(site.site)
                  : null,
              continueMap: _offers('mapping_start') ? () => continueMap(site.site) : null,
              remap: _offers('mapping_start') && site.map ? () => remap(site.site) : null,
              markDock: _offers('mark_dock') ? _markDock : null,
              localize: _offers('localize')
                  ? () => _tool('localize', t('site_localize'), t('localized'))
                  : null,
              recordTags: _offers('record_tags')
                  ? () => _tool('record_tags', t('site_record_tags'), t('tags_recorded'))
                  : null,
            )
          : SiteActions(
              use: _offers('load_site') ? () => useSite(site.site) : null,
              rename: _offers('rename_site') ? () => renameSite(site.site) : null,
              delete: _offers('delete_site') ? () => deleteSite(site.site) : null,
            ),
    );
  }

  /// A picked route: the active site's is loaded, renamed and deleted as without sites; another
  /// site's is only shown, with a way to use its site.
  Widget _pickedRoute(SitesBook book, SiteInfo site, String? busy) {
    final route = book.pickedRoute;
    if (route == null) return Center(child: CircularProgressIndicator(color: Palette.auto));
    final index = book.routes[site.site]!.indexOf(route);
    final own = site.active;
    final switching = running == 'use' && runningSite == site.site;
    return RouteDetail(
      key: ValueKey('route-detail-${site.site}'),
      route: route,
      title: routeTitle(route, _language),
      duration: routeDuration(route, _client.state.speed?.target ?? 0.5),
      asking: book.describing(site.site, route.file),
      loading: _loading,
      onLoad: () => _load(route),
      onRename: _offers('rename_route') ? () => _rename(route, index) : null,
      onDelete: _offers('delete_route') ? () => _delete(route, index) : null,
      changing: _changing,
      locked: !own,
      compact: true,
      // whose route it is, and why using its site waits
      note: own
          ? null
          : [
              (refusedSite == site.site ? refusal : null) ??
                  t('site_route_other', {'site': site.site}),
              ?busy,
            ].join('\n'),
      action: own || !_offers('load_site')
          ? null
          : FilledButton.icon(
              key: const ValueKey('route-site-use'),
              onPressed: busy == null && running == null ? () => useSite(site.site) : null,
              icon: switching
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.swap_horiz_rounded),
              label: Text(
                switching
                    ? t('site_switching', {'site': site.site})
                    : t('site_use_named', {'site': site.site}),
              ),
            ),
      t: t,
    );
  }
}
