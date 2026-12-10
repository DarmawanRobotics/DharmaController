import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';
import '../drive_controller.dart';

/// The fast-pivot buttons ⟲ and ⟳ by the turn stick, each a glove's square: hold to turn in place
/// at the robot's full turn rate, release to stop ([PivotControl]). Grey while a stick is moved.
class PivotButtons extends StatelessWidget {
  const PivotButtons({super.key, required this.c});

  final DriveController c;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c.pivot,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PivotButton(c: c, direction: 1),
          const SizedBox(width: Gap.s),
          _PivotButton(c: c, direction: -1),
        ],
      ),
    );
  }
}

class _PivotButton extends StatefulWidget {
  const _PivotButton({required this.c, required this.direction});

  final DriveController c;

  /// 1 ⟲ (counter-clockwise), -1 ⟳ (clockwise).
  final int direction;

  @override
  State<_PivotButton> createState() => _PivotButtonState();
}

class _PivotButtonState extends State<_PivotButton> {
  int? _pointer;

  void _down(PointerDownEvent event) {
    if (_pointer != null || !widget.c.pivot.ready) return;
    _pointer = event.pointer;
    HapticFeedback.selectionClick();
    widget.c.pivot.start(widget.direction);
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    widget.c.pivot.end(widget.direction);
  }

  @override
  void dispose() {
    // taken off the screen while a finger held it: the turn ends
    if (_pointer != null) widget.c.pivot.end(widget.direction);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pivot = widget.c.pivot;
    final left = widget.direction > 0;
    final held = pivot.held == widget.direction;
    final enabled = held || pivot.ready;
    final s = widget.c.s;
    final label = s.t(left ? 'pivot_left' : 'pivot_right');
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Tooltip(
        message: label,
        child: Listener(
          key: ValueKey('pivot-${left ? 'left' : 'right'}'),
          onPointerDown: _down,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            width: Hit.glove,
            height: Hit.glove,
            decoration: BoxDecoration(
              color: held ? Palette.auto : Palette.glass,
              borderRadius: BorderRadius.circular(Shape.control),
              border: Border.all(color: held ? Palette.auto : Palette.line),
            ),
            child: Icon(
              left ? Icons.rotate_left_rounded : Icons.rotate_right_rounded,
              size: 30,
              color: held
                  ? Palette.ink
                  : enabled
                  ? Palette.text
                  : Palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}
