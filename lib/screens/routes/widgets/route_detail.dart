import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import 'route_figure.dart';
import 'route_painter.dart';

/// The picked route: its shape on a map, its figures and the button that loads it (a glove high);
/// renaming it on the left and deleting it on the right, apart, when the robot offers that. A
/// route of a site that is not the active one is only shown ([locked]): a [note] says why, and
/// [action] (using its site) takes the load button's place.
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
    this.changing,
    this.waiting = false,
    this.locked = false,
    this.note,
    this.action,
    this.compact = false,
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

  /// The route is being renamed ('rename') or deleted ('delete'): that button spins, and both
  /// wait, as the load button does.
  final String? changing;

  /// A site is being used or mapped: loading, renaming and deleting wait for it (the robot's
  /// active site, whose routes these are, is changing).
  final bool waiting;

  /// Its site is not the active one: there is no renaming, deleting or load button.
  final bool locked;

  /// Lines under its file: why it is [locked], why its [action] waits.
  final String? note;

  /// In the load button's place when [locked] (use the route's site).
  final Widget? action;

  /// A narrow pane (beside the sites): the figures over a button as wide as the pane.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final points = route.points;
    final figures = [
      if (points != null) ...[
        RouteFigure(label: t('route_length'), value: formatDistance(route.length)),
        RouteFigure(label: t('route_stop_points'), value: '${route.stops}'),
        if (duration != null) RouteFigure(label: t('route_takes'), value: '≈ $duration'),
      ],
    ];
    final button = locked
        ? action
        : FilledButton(
            key: const ValueKey('route-load'),
            onPressed: loading || changing != null || waiting ? null : onLoad,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, Hit.glove),
              padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
            ),
            child: loading
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(t('route_load')),
          );
    final edits = !locked && (onRename != null || onDelete != null);
    // the route is drawn between the words over it: the title (and renaming and deleting) above,
    // the figures (and in a narrow pane the button) below
    const room = RoutePainter.defaultRoom;
    final drawn = room.copyWith(
      top: room.top + (edits ? Hit.min + Gap.s : 0),
      bottom: compact && button != null ? room.bottom + Hit.glove - Gap.s : room.bottom,
    );
    return Padding(
      padding: const EdgeInsets.only(left: Gap.s),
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
                  : CustomPaint(painter: RoutePainter(points, room: drawn)),
            ),
            Positioned(
              left: Gap.l,
              top: 14,
              right: Gap.l,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  if (note != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      note!,
                      key: const ValueKey('route-note'),
                      style: Txt.body.copyWith(color: Palette.caution),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (edits) ...[const SizedBox(height: Gap.s), _edits()],
                ],
              ),
            ),
            Positioned(
              left: Gap.l,
              right: Gap.l,
              bottom: 14,
              child: compact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (figures.isNotEmpty)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: figures,
                            ),
                          ),
                        if (button != null) ...[
                          const SizedBox(height: 10),
                          SizedBox(height: Hit.glove, child: button),
                        ],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // the figures give way to the button: smaller, never cut
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.bottomLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: figures,
                              ),
                            ),
                          ),
                        ),
                        ?button,
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Renaming on the left and deleting on the right, apart, so one is not hit for the other (one
  /// over the other in a pane too narrow for both); both off while the route is loaded, renamed
  /// or deleted, the one under way spinning, and while a site change runs.
  Widget _edits() {
    final enabled = !loading && changing == null && !waiting;
    Widget icon(String what, IconData icon) => changing == what
        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(icon);
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowSpacing: Gap.s,
      children: [
        if (onRename != null)
          OutlinedButton.icon(
            key: const ValueKey('route-rename'),
            onPressed: enabled ? onRename : null,
            icon: icon('rename', Icons.drive_file_rename_outline_rounded),
            label: Text(t('route_rename')),
          ),
        if (onDelete != null)
          OutlinedButton.icon(
            key: const ValueKey('route-delete'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Palette.stop,
              side: BorderSide(color: enabled ? Palette.stop : Palette.line),
            ),
            onPressed: enabled ? onDelete : null,
            icon: icon('delete', Icons.delete_outline_rounded),
            label: Text(t('route_delete')),
          ),
      ],
    );
  }
}
