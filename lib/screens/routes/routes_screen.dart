import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import 'route_words.dart';
import 'widgets/route_detail.dart';
import 'widgets/route_row.dart';

/// The routes recorded on the robot, newest first: when each was recorded, how long it is, its
/// stop points and the time it takes, and its shape on a map; load the one picked for the patrol.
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

  /// Files whose details are being asked for (`route_info`).
  final _asking = <String>{};

  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);
  String get _language => widget.services.settings.language;

  @override
  void initState() {
    super.initState();
    // after the first frame: asking the robot marks the screen below busy, which rebuilds it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetch();
    });
  }

  Future<void> _fetch() async {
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
    setState(() {
      _error = result.ok ? null : (result.message.isEmpty ? t('failed') : result.message);
      _routes = routes;
      _picked = 0;
    });
    _describe(0);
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
    if (result.ok) Navigator.of(context).pop();
  }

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
                  IconButton(
                    onPressed: _routes == null ? null : _fetch,
                    tooltip: t('refresh'),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
