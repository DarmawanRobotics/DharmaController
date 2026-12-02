import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../protocol/messages.dart';
import '../theme.dart';

/// Where the PTZ camera points: pan, tilt and zoom, small over the picture; JOY when the sticks
/// move it.
class PtzReadout extends StatelessWidget {
  const PtzReadout({super.key, required this.status, this.joystick = false});

  final PtzStatus? status;
  final bool joystick;

  @override
  Widget build(BuildContext context) {
    final ptz = status;
    Widget figure(String label, String value) => Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(label, style: Txt.micro.copyWith(fontSize: 9)),
          const SizedBox(width: 3),
          Text(value, style: Txt.figure.copyWith(fontSize: 12.5)),
        ],
      ),
    );
    return IgnorePointer(
      child: Container(
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('PTZ', style: Txt.micro.copyWith(color: Palette.auto, fontSize: 10)),
            if (ptz == null)
              figure('', '–')
            else ...[
              figure('P', '${ptz.pan.round()}°'),
              figure('T', '${ptz.tilt.round()}°'),
              figure('Z', '${ptz.zoom.toStringAsFixed(1)}×'),
            ],
            if (joystick) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Palette.auto,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('JOY', style: Txt.micro.copyWith(color: Palette.night)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The PTZ camera's keys: held arrows pan and tilt, − and + zoom, the target sends it home, and
/// JOY hands the sticks to the camera (the robot stands still meanwhile).
class PtzKeys extends StatelessWidget {
  const PtzKeys({
    super.key,
    required this.onMove,
    required this.onHome,
    required this.joystick,
    required this.onJoystick,
    this.enabled = true,
    this.joyLabel = 'JOY',
  });

  /// pan, tilt, zoom in -1..1 while held; zeros on release.
  final void Function(double pan, double tilt, double zoom) onMove;
  final VoidCallback onHome;

  /// The sticks move the camera now.
  final bool joystick;
  final VoidCallback onJoystick;
  final bool enabled;
  final String joyLabel;

  @override
  Widget build(BuildContext context) {
    Widget gap([double w = 4]) => SizedBox(width: w);
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: const Color(0xD90B1216),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _hold(Icons.keyboard_arrow_left_rounded, -1, 0, 0),
          gap(),
          _hold(Icons.keyboard_arrow_up_rounded, 0, 1, 0),
          gap(),
          _hold(Icons.keyboard_arrow_down_rounded, 0, -1, 0),
          gap(),
          _hold(Icons.keyboard_arrow_right_rounded, 1, 0, 0),
          _divider(),
          _hold(Icons.zoom_out_rounded, 0, 0, -1),
          gap(),
          _hold(Icons.zoom_in_rounded, 0, 0, 1),
          _divider(),
          _tap(Icons.center_focus_strong_rounded, onHome),
          gap(6),
          _JoyToggle(on: joystick, label: joyLabel, onTap: enabled ? onJoystick : null),
        ],
      ),
    );
  }

  Widget _divider() => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 7),
    color: Palette.line,
  );

  Widget _hold(IconData icon, double pan, double tilt, double zoom) {
    return _HoldKey(
      enabled: enabled,
      onDown: () => onMove(pan, tilt, zoom),
      onUp: () => onMove(0, 0, 0),
      child: Container(
        width: 38,
        height: 34,
        decoration: BoxDecoration(color: Palette.raised, borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 21, color: Palette.text),
      ),
    );
  }

  Widget _tap(IconData icon, VoidCallback onTap) {
    return Material(
      color: Palette.raised,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap();
              }
            : null,
        child: SizedBox(width: 38, height: 34, child: Icon(icon, size: 18, color: Palette.text)),
      ),
    );
  }
}

/// JOY: lit when the sticks move the camera.
class _JoyToggle extends StatelessWidget {
  const _JoyToggle({required this.on, required this.label, required this.onTap});

  final bool on;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = on ? Palette.night : Palette.text;
    return Material(
      color: on ? Palette.auto : Palette.raised,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            height: 34,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sports_esports_rounded, size: 17, color: ink),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: Txt.label.copyWith(fontWeight: FontWeight.w700, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Down: start; up or cancelled: stop. Dims while held.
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
        opacity: widget.enabled ? (_down ? 0.5 : 1) : 0.35,
        child: widget.child,
      ),
    );
  }
}
