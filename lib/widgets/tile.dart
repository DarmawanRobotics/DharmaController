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
    this.active = false,
    this.busy = false,
    this.width = 64,
    this.height = 46,
    this.framed = true,
  });

  final IconData icon;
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

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = enabled ? tint : Palette.muted.withValues(alpha: 0.45);
    return Semantics(
      button: true,
      label: label,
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
                  height: height < 40 ? 16 : 20,
                  child: Center(
                    child: busy
                        ? SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.8, color: tint),
                          )
                        : Icon(icon, size: height < 40 ? 16 : 19, color: color),
                  ),
                ),
                SizedBox(height: height < 40 ? 2 : 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  // a long label gets smaller, it is not cut
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      style: Txt.micro.copyWith(
                        fontSize: 10,
                        letterSpacing: 0.4,
                        color: enabled ? Palette.text : Palette.muted.withValues(alpha: 0.5),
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
  }
}
