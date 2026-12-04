import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import 'route_figure.dart';
import 'route_painter.dart';

/// The picked route: its shape on a map, its figures and the button that loads it.
class RouteDetail extends StatelessWidget {
  const RouteDetail({
    super.key,
    required this.route,
    required this.title,
    required this.duration,
    required this.asking,
    required this.loading,
    required this.onLoad,
    required this.t,
  });

  final RouteInfo route;
  final String title;

  /// How long the patrol takes, as text; null while the route's points are not known.
  final String? duration;

  /// The robot is being asked for the route's points.
  final bool asking;

  /// The route is being loaded.
  final bool loading;
  final VoidCallback onLoad;
  final String Function(String key) t;

  @override
  Widget build(BuildContext context) {
    final points = route.points;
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
                  ? Center(child: Text(asking ? '…' : t('route_no_preview'), style: Txt.small))
                  : CustomPaint(painter: RoutePainter(points)),
            ),
            Positioned(
              left: 16,
              top: 14,
              right: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Txt.title.copyWith(fontSize: 20)),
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
                    RouteFigure(label: t('route_length'), value: formatDistance(route.length)),
                    RouteFigure(label: t('route_stop_points'), value: '${route.stops}'),
                    if (duration != null)
                      RouteFigure(label: t('route_takes'), value: '≈ $duration'),
                  ],
                  const Spacer(),
                  FilledButton(
                    onPressed: loading ? null : onLoad,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: loading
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
