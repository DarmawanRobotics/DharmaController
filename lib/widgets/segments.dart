import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// One choice of a [Segments] switch.
class Segment<T> {
  const Segment(this.value, this.label, {this._color, this.icon});

  final T value;
  final String label;

  /// The fill when selected.
  Color get color => _color ?? Palette.text;
  final Color? _color;
  final IconData? icon;
}

/// A segmented switch with square ends: AUTO / REMOTE, the speed level, the camera.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelect,
    this.height = 36,
    this.minWidth = 44,
    this.busy = false,
    this.fontSize = 12,
    this.padding = 10,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T>? onSelect;
  final double height;
  final double minWidth;
  final bool busy;
  final double fontSize;

  /// Room left and right of each label.
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Palette.night,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Palette.edge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (final segment in segments) _segment(segment, segment.value == selected)],
      ),
    );
  }

  /// The words on a selected segment filled with [fill]: near-black or white, whichever has the
  /// more contrast with it (REMOTE's orange in the light look takes the dark one).
  static Color inkOn(Color fill) {
    const dark = Color(0xFF080D10);
    final l = fill.computeLuminance();
    final onWhite = 1.05 / (l + 0.05);
    final onDark = (l + 0.05) / (dark.computeLuminance() + 0.05);
    return onDark >= onWhite ? dark : Colors.white;
  }

  Widget _segment(Segment<T> segment, bool on) {
    final ink = on ? inkOn(segment.color) : Palette.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: on || onSelect == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onSelect!(segment.value);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: BoxConstraints(minWidth: minWidth),
        padding: EdgeInsets.symmetric(horizontal: padding),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? segment.color : Colors.transparent,
          borderRadius: BorderRadius.circular(Shape.control),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (segment.icon != null) ...[
              Icon(segment.icon, size: 15, color: ink),
              const SizedBox(width: 5),
            ],
            Text(
              segment.label.toUpperCase(),
              style: Txt.label.copyWith(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: ink,
              ),
            ),
            if (on && busy) ...[
              const SizedBox(width: 6),
              SizedBox.square(
                dimension: 10,
                child: CircularProgressIndicator(strokeWidth: 1.5, color: ink),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
