import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../net/teleop_client.dart';
import '../protocol/messages.dart';
import '../theme/theme.dart';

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

  // ---------------------------------------------------------------- words for a route

  static const _monthsId = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  static const _monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _title(RouteInfo route) {
    if (route.name.isNotEmpty) return route.name;
    final at = route.recorded;
    if (at == null) return route.baseName;
    final months = _language == 'id' ? _monthsId : _monthsEn;
    return '${at.day} ${months[at.month - 1]} ${at.year}';
  }

  String _subtitle(RouteInfo route) {
    final at = route.recorded;
    final time = at == null
        ? ''
        : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    if (route.points == null) return time.isEmpty ? route.baseName : time;
    return [
      if (time.isNotEmpty) time,
      formatDistance(route.length),
      t('route_stops', {'n': route.stops}),
    ].join('  ·  ');
  }

  /// Minutes the patrol takes: walking at the patrol speed, then waiting at the stop points.
  String? _duration(RouteInfo route) {
    if (route.points == null) return null;
    final speed = widget.services.client.state.speed?.target ?? 0.5;
    final seconds = route.length / math.max(0.1, speed) + route.dwell;
    return formatDuration(seconds);
  }

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    final Widget body;
    if (routes == null) {
      body = const Center(child: CircularProgressIndicator(color: Palette.auto));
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
              itemBuilder: (context, i) => _RouteRow(
                title: _title(routes[i]),
                subtitle: _subtitle(routes[i]),
                selected: i == _picked,
                onTap: () => _pick(i),
              ),
            ),
          ),
          Expanded(child: _detail(routes[_picked])),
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

  /// The picked route: its shape on a map, its figures and the button that loads it.
  Widget _detail(RouteInfo route) {
    final points = route.points;
    final duration = _duration(route);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 16, 16),
      child: Container(
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: points == null || points.length < 2
                  ? Center(
                      child: Text(
                        _asking.contains(route.file) ? '…' : t('route_no_preview'),
                        style: Txt.small,
                      ),
                    )
                  : CustomPaint(painter: _RoutePainter(points)),
            ),
            Positioned(
              left: 16,
              top: 14,
              right: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title(route), style: Txt.title.copyWith(fontSize: 20)),
                  const SizedBox(height: 2),
                  Text(route.baseName, style: Txt.small),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (points != null) ...[
                    _Figure(label: t('route_length'), value: formatDistance(route.length)),
                    _Figure(label: t('route_stop_points'), value: '${route.stops}'),
                    if (duration != null) _Figure(label: t('route_takes'), value: '≈ $duration'),
                  ],
                  const Spacer(),
                  FilledButton(
                    onPressed: _loading ? null : _load,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: _loading
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            t('route_load'),
                            style: Txt.label.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF221303),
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

/// One route in the list: when, and how long.
class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Palette.auto.withValues(alpha: 0.14) : Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? Palette.auto : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Txt.label.copyWith(fontSize: 15), maxLines: 1),
              const SizedBox(height: 3),
              Text(subtitle, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

/// A figure of the picked route: a small label over its value.
class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: Txt.micro),
          const SizedBox(height: 3),
          Text(value, style: Txt.figure.copyWith(fontSize: 17)),
        ],
      ),
    );
  }
}

/// A route's shape: its path, the start (ring) and the way it goes (arrow), its stop points.
class _RoutePainter extends CustomPainter {
  _RoutePainter(this.points);

  final List<RoutePoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    // room for the title above and the figures below
    final area = Rect.fromLTRB(32, 64, size.width - 32, size.height - 80);
    if (area.width <= 0 || area.height <= 0) return;
    final scale = math.min(
      area.width / math.max(1, maxX - minX),
      area.height / math.max(1, maxY - minY),
    );
    final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;
    Offset at(RoutePoint p) => area.center + Offset((p.x - cx) * scale, -(p.y - cy) * scale);

    // a metre grid, faint
    final grid = Paint()
      ..color = const Color(0x0FFFFFFF)
      ..strokeWidth = 1;
    final step = scale >= 24 ? 1.0 : (scale >= 6 ? 5.0 : 10.0);
    for (var x = (minX / step).floor() * step; x <= maxX + step; x += step) {
      final o = at(RoutePoint(x, cy, 0));
      canvas.drawLine(Offset(o.dx, 0), Offset(o.dx, size.height), grid);
    }
    for (var y = (minY / step).floor() * step; y <= maxY + step; y += step) {
      final o = at(RoutePoint(cx, y, 0));
      canvas.drawLine(Offset(0, o.dy), Offset(size.width, o.dy), grid);
    }

    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final p in points.skip(1)) {
      final o = at(p);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = Palette.auto.withValues(alpha: 0.15),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = Palette.auto,
    );

    // the way it goes, a little after the start
    final start = at(points.first);
    final next = at(points[math.min(points.length - 1, 4)]);
    final dir = next - start;
    if (dir.distance > 1) {
      final u = dir / dir.distance;
      final tip = start + u * 26;
      final side = Offset(-u.dy, u.dx) * 6;
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo((tip - u * 11 + side).dx, (tip - u * 11 + side).dy)
          ..lineTo((tip - u * 11 - side).dx, (tip - u * 11 - side).dy)
          ..close(),
        Paint()..color = Palette.text,
      );
    }
    for (final p in points.where((p) => p.isStop)) {
      final o = at(p);
      canvas.drawCircle(o, 6, Paint()..color = Palette.caution);
      canvas.drawCircle(
        o,
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Palette.night,
      );
    }
    canvas.drawCircle(start, 9, Paint()..color = Palette.night);
    canvas.drawCircle(
      start,
      9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Palette.ok,
    );
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.points != points;
}
