import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/toast.dart';
import 'route_words.dart';
import 'widgets/route_detail.dart';
import 'widgets/route_name_dialog.dart';
import 'widgets/route_row.dart';

/// The routes recorded on the robot, newest first: when each was recorded, how long it is, its
/// stop points and the time it takes, and its shape on a map; load the one picked for the patrol,
/// and rename or delete it when the robot offers that (`rename_route`, `delete_route`). Also the
/// site's charging point: the robot's place now, when the robot offers `mark_dock`.
class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key, required this.services, required this.onRun});

  final Services services;
  final RunCommand onRun;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  List<RouteInfo>? _routes;
  String? _error;
  int _picked = 0;
  bool _loading = false;

  /// The picked route is being renamed or deleted.
  bool _changing = false;

  /// The charging point is being set.
  bool _marking = false;

  /// The message shown over the page (the drive screen's own toasts are under it).
  Toast? _toast;
  Timer? _toastTimer;

  /// Files whose details are being asked for (`route_info`).
  final _asking = <String>{};

  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);
  String get _language => widget.services.settings.language;

  bool _offers(String command) => widget.services.client.welcome?.has(command) ?? false;

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // after the first frame: asking the robot marks the screen below busy, which rebuilds it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetch();
    });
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
    final routes = [
      if (data is List)
        for (final entry in data) ?RouteInfo.fromJson(entry),
    ];
    // newest first
    routes.sort((a, b) {
      final ta = a.recorded, tb = b.recorded;
      if (ta == null || tb == null) return b.file.compareTo(a.file);
      return tb.compareTo(ta);
    });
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
    final welcome = widget.services.client.welcome;
    if (route.points != null || _asking.contains(route.file)) return;
    if (!(welcome?.has('route_info') ?? false)) return;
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

  Future<void> _load() async {
    final routes = _routes;
    if (routes == null || routes.isEmpty) return;
    setState(() => _loading = true);
    final result = await widget.onRun(
      'load_route',
      args: {'file': routes[_picked].file},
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

  /// Asks first, then has the robot delete the picked route and lists the routes again. The
  /// robot moves the file to the site's `routes/.deleted/`, so it can be restored by hand; it
  /// refuses while the route is being recorded or driven.
  Future<void> _delete() async {
    final routes = _routes;
    if (routes == null || routes.isEmpty || _changing) return;
    final index = _picked;
    final route = routes[index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.panel,
        title: Text(
          t('route_delete_title', {'name': routeTitle(route, _language)}),
          style: Txt.title,
        ),
        content: Text(t('route_delete_body', {'file': route.file}), style: Txt.body),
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
    _show(Toast(t('route_deleted'), color: Palette.ok, icon: Icons.delete_rounded));
    await _fetch(near: index);
  }

  /// Renames the picked route's file (`rename_route {file, to}`: the robot adds `.csv`), keeps it
  /// picked under its new file and lists the routes again. The robot refuses a name that breaks
  /// the rule or is taken, and a route being recorded or driven.
  Future<void> _rename() async {
    final routes = _routes;
    if (routes == null || routes.isEmpty || _changing) return;
    final index = _picked;
    final route = routes[index];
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
    _show(Toast(t('route_renamed'), color: Palette.ok, icon: Icons.check_circle_rounded));
    // the robot keeps the route under its new file: it stays picked
    final data = result.data;
    final file = data is Map && data['file'] is String ? data['file'] as String : route.file;
    await _fetch(keep: file, near: index);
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
    _show(
      Toast(
        data is Map
            ? t('mark_dock_done_at', {'x': at(data['x']), 'y': at(data['y'])})
            : t('mark_dock_done'),
        color: Palette.ok,
        icon: Icons.ev_station_rounded,
      ),
    );
  }

  void _show(Toast toast) {
    _toastTimer?.cancel();
    setState(() => _toast = toast);
    // a failure stays long enough to read
    final long = toast.color == Palette.stop;
    _toastTimer = Timer(Duration(milliseconds: long ? 6000 : 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  /// What the robot refused, with its own words.
  void _failed(String what, CommandResult result) => _show(
    Toast(
      '$what: ${result.message.isEmpty ? t('failed') : result.message}',
      color: Palette.stop,
      icon: Icons.error_rounded,
    ),
  );

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    final Widget body;
    if (routes == null) {
      body = Center(child: CircularProgressIndicator(color: Palette.auto));
    } else if (_error != null) {
      body = Center(
        child: Text(_error!, style: Txt.body.copyWith(color: Palette.stop)),
      );
    } else if (routes.isEmpty) {
      body = Center(
        child: Text(t('no_routes'), style: Txt.body.copyWith(color: Palette.muted)),
      );
    } else {
      body = Row(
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
              route: routes[_picked],
              title: routeTitle(routes[_picked], _language),
              duration: routeDuration(
                routes[_picked],
                widget.services.client.state.speed?.target ?? 0.5,
              ),
              asking: _asking.contains(routes[_picked].file),
              loading: _loading,
              onLoad: _load,
              onRename: _offers('rename_route') ? _rename : null,
              onDelete: _offers('delete_route') ? _delete : null,
              changing: _changing,
              t: t,
            ),
          ),
        ],
      );
    }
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
                  Expanded(child: Text(t('routes'), style: Txt.title)),
                  if (_offers('mark_dock'))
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
                    onPressed: _routes == null ? null : _fetch,
                    tooltip: t('refresh'),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: body),
                  Positioned(
                    key: const ValueKey('route-toast'),
                    left: 16,
                    right: 16,
                    top: 0,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _toast == null
                            ? const SizedBox.shrink()
                            : ToastView(key: ValueKey(_toast), toast: _toast!),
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
}
