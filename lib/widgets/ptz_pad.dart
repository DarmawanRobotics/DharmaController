import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../protocol/messages.dart';
import '../theme.dart';

/// Moves a pan-tilt-zoom camera while a key is held: the arrows pan and tilt, − and + zoom,
/// the middle sends it home. Its pose reads above.
class PtzPad extends StatelessWidget {
  const PtzPad({
    super.key,
    required this.status,
    required this.onMove,
    required this.onHome,
    this.enabled = true,
  });

  final PtzStatus? status;

  /// pan, tilt, zoom in -1..1 while held; zeros on release.
  final void Function(double pan, double tilt, double zoom) onMove;
  final VoidCallback onHome;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ptz = status;
    Widget gap() => const SizedBox(width: 4);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xCC0B1216),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PTZ', style: Txt.micro.copyWith(color: Palette.auto)),
                const SizedBox(height: 2),
                Text(
                  ptz == null
                      ? '–'
                      : '${ptz.pan.round()}° ${ptz.tilt.round()}° ${ptz.zoom.toStringAsFixed(1)}×',
                  style: Txt.figure.copyWith(fontSize: 11, color: Palette.muted),
                ),
              ],
            ),
          ),
          _key(Icons.keyboard_arrow_left_rounded, -1, 0, 0),
          gap(),
          _key(Icons.keyboard_arrow_up_rounded, 0, 1, 0),
          gap(),
          _key(Icons.keyboard_arrow_down_rounded, 0, -1, 0),
          gap(),
          _key(Icons.keyboard_arrow_right_rounded, 1, 0, 0),
          const SizedBox(width: 10),
          _key(Icons.zoom_out_rounded, 0, 0, -1),
          gap(),
          _key(Icons.zoom_in_rounded, 0, 0, 1),
          const SizedBox(width: 10),
          Material(
            color: Palette.raised,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onHome();
                    }
                  : null,
              child: const SizedBox(
                width: 34,
                height: 30,
                child: Icon(Icons.center_focus_strong_rounded, size: 17, color: Palette.text),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A key held to move: pan, tilt or zoom.
  Widget _key(IconData icon, double pan, double tilt, double zoom) {
    return _HoldKey(
      enabled: enabled,
      onDown: () => onMove(pan, tilt, zoom),
      onUp: () => onMove(0, 0, 0),
      child: Container(
        width: 34,
        height: 30,
        decoration: BoxDecoration(color: Palette.raised, borderRadius: BorderRadius.circular(9)),
        child: Icon(icon, size: 20, color: Palette.text),
      ),
    );
  }
}

/// Down: start; up or cancelled: stop. Lights while held.
class _HoldKey extends StatefulWidget {
  const _HoldKey({
    required this.onDown,
    required this.onUp,
    required this.child,
    this.enabled = true,
  });

  final VoidCallback onDown;
  final VoidCallback onUp;
  final Widget child;
  final bool enabled;

  @override
  State<_HoldKey> createState() => _HoldKeyState();
}

class _HoldKeyState extends State<_HoldKey> {
  bool _down = false;

  void _set(bool down) {
    if (!widget.enabled || down == _down) return;
    setState(() => _down = down);
    if (down) {
      HapticFeedback.selectionClick();
      widget.onDown();
    } else {
      widget.onUp();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 90),
        opacity: widget.enabled ? (_down ? 0.55 : 1) : 0.35,
        child: widget.child,
      ),
    );
  }
}
