import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// The camera or the map, full screen or as the small framed box that swaps them on tap.
///
/// The same widget in both places, so a view keeps its state (the decoded video) when moved.
class ViewBox extends StatelessWidget {
  const ViewBox({super.key, required this.child, this.onTap});

  final Widget child;

  /// Set for the small box.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final small = onTap != null;
    final radius = BorderRadius.circular(small ? Shape.panel : 0);
    final frame = Border.all(color: Palette.tint.withValues(alpha: 0.35));
    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: radius, border: small ? frame : null),
        child: ClipRRect(
          borderRadius: radius,
          clipBehavior: small ? Clip.antiAlias : Clip.none,
          // the video and the map repaint on their own, not with the controls over them
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}
