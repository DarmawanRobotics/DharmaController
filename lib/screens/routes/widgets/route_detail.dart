import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import 'route_figure.dart';
import 'route_painter.dart';

/// The picked route: its shape on a map, its figures and the button that loads it; renaming and
/// deleting it when the robot offers that.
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
    this.onRename,
    this.onDelete,
    this.changing = false,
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

  /// Gives the route a name of its own; null when the robot cannot (no `rename_route`).
  final VoidCallback? onRename;

  /// Deletes the route on the robot; null when the robot cannot (no `delete_route`).
  final VoidCallback? onDelete;

  /// The route is being renamed or deleted: both wait.
  final bool changing;

  @override
  Widget build(BuildContext context) {
    final points = route.points;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 16, 16),
      child: Container(
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(Shape.panel),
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
              right: 8,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Txt.title.copyWith(fontSize: 20),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        // the file the robot keeps it in: what a rename changes
                        Text(
                          route.file.split('/').last,
                          style: Txt.small,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (changing)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else ...[
                    if (onRename != null)
                      IconButton(
                        key: const ValueKey('route-rename'),
                        tooltip: t('route_rename'),
                        onPressed: loading ? null : onRename,
                        icon: const Icon(Icons.drive_file_rename_outline_rounded),
                      ),
                    if (onDelete != null)
                      IconButton(
                        key: const ValueKey('route-delete'),
                        tooltip: t('route_delete'),
                        onPressed: loading ? null : onDelete,
                        icon: Icon(Icons.delete_outline_rounded, color: Palette.stop),
                      ),
                  ],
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
                    onPressed: loading || changing ? null : onLoad,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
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
