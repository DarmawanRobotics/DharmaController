import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';
import '../theme/theme.dart';

/// Where the PTZ camera points: pan, tilt and zoom, small over the picture; JOY when the sticks
/// move it.
class PtzReadout extends StatelessWidget {
  const PtzReadout({super.key, required this.status, this.joystick = false});

  static List<Shadow> get _shadow => [Shadow(color: Palette.shade.withAlpha(0xE6), blurRadius: 6)];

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
          Text(label, style: Txt.micro.copyWith(fontSize: 10, shadows: _shadow)),
          const SizedBox(width: 3),
          Text(
            value,
            style: Txt.figure.copyWith(fontSize: 15, fontWeight: FontWeight.w700, shadows: _shadow),
          ),
        ],
      ),
    );
    return IgnorePointer(
      child: Container(
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'PTZ',
              style: Txt.micro.copyWith(color: Palette.auto, fontSize: 11, shadows: _shadow),
            ),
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
                child: Text('JOY', style: Txt.micro.copyWith(color: Palette.ink)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The PTZ camera's keys: held arrows pan and tilt, − and + zoom, the target sends it home, and
/// JOY: the sticks move the PTZ camera (the robot stands still), for a handheld without a
/// D-pad; lit while on.
class PtzJoyChip extends StatelessWidget {
  const PtzJoyChip({super.key, required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = on ? Palette.ink : Palette.text;
    return Material(
      color: on ? Palette.auto : Palette.veil.withAlpha(0xD9),
      borderRadius: BorderRadius.circular(Shape.control),
      child: InkWell(
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: () {
          HapticFeedback.mediumImpact();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'JOY PTZ',
                style: Txt.label.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
