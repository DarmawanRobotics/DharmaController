import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// A square tile with an icon over a short label: the robot's actions, the tools.
class Tile extends StatelessWidget {
  const Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this._tint,
    this.glyph,
    this.active = false,
    this.busy = false,
    this.width = 64,
    this.height = 46,
    this.framed = true,
    this.tooltip,
    this.toggled,
  });

  final IconData icon;

  /// Drawn instead of [icon] when given (a gait's glyph): in the colour the icon would have, as
  /// tall as it would be and as wide as it needs.
  final Widget Function(Color color, double size)? glyph;

  final String label;
  final VoidCallback? onPressed;
  Color get tint => _tint ?? Palette.text;
  final Color? _tint;

  /// Lit: recording, patrolling, the mode it is in.
  final bool active;
  final bool busy;
  final double width;
  final double height;

  /// A raised box with an edge; off for the tools of the bottom bar.
  final bool framed;

  /// The whole name when [label] is a short one: a long press shows it, and a screen reader says
  /// it instead of [label].
  final String? tooltip;

  /// A tile that switches something on and off: whether it is on now; null for one that runs an
  /// action.
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    // off, it still reads (3:1 and more on a panel): a greyed tile says why nothing happens
    final off = Palette.muted.withValues(alpha: 0.7);
    final color = enabled ? tint : off;
    final small = height < 40;
    final size = small ? 16.0 : 19.0;
    final tooltip = this.tooltip;
    final tile = Semantics(
      button: true,
      toggled: toggled,
      label: tooltip ?? label,
      child: Material(
        color: active
            ? tint.withValues(alpha: 0.16)
            : (framed ? Palette.raised : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Shape.control),
          side: BorderSide(
            color: active
                ? tint.withValues(alpha: 0.8)
                : (framed ? Palette.edge : Colors.transparent),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Shape.control),
          onTap: busy || !enabled
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
          child: SizedBox(
            width: width,
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: small ? 16 : 20,
                  child: Center(
                    child: busy
                        ? SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.8, color: tint),
                          )
                        : glyph?.call(color, size) ?? Icon(icon, size: size, color: color),
                  ),
                ),
                SizedBox(height: small ? 2 : 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  // only a label too long for the tile gets smaller; it is never cut
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // with a whole name the short one is not said as well
                    child: ExcludeSemantics(
                      excluding: tooltip != null,
                      child: Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        style: Txt.micro.copyWith(
                          letterSpacing: 0.4,
                          color: enabled ? Palette.text : off,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null
        ? tile
        : Tooltip(message: tooltip, excludeFromSemantics: true, child: tile);
  }
}
