import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/build_probe.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// [metres] beside the route in words, + left of the route's way and - right: "0.45 m kanan",
/// the size with two decimals; "- m" while the robot cannot say.
String besideRoute(Services s, double? metres) {
  if (metres == null) return '- m';
  return s.t(metres > 0 ? 'beside_left' : 'beside_right', {'d': metres.abs().toStringAsFixed(2)});
}

/// Path shift passing an obstacle on the route (docs/briefs/path-shift.md): how far the robot is
/// beside the route now, "Geser 0.45 m kanan", under the pill of what the route does. Amber while
/// the robot still slides to its target, plain once there.
class PathShiftChip extends StatelessWidget {
  const PathShiftChip({super.key, required this.text, required this.sliding});

  final String text;

  /// The robot still slides to its target.
  final bool sliding;

  /// Amber while [sliding], else the plain text colour.
  Color get color => sliding ? Palette.caution : Palette.text;

  /// The chip of [shift]; null while it shows none (not passing, on the route, or a robot that
  /// does not say).
  static PathShiftChip? of(Services s, PathShift? shift) {
    if (shift == null || !shift.shown) return null;
    return PathShiftChip(
      key: const ValueKey('path-shift'),
      text: s.t('path_shift', {'d': besideRoute(s, shift.offset)}),
      sliding: shift.sliding,
    );
  }

  /// What of the robot's state the chip shows: the drive screen builds it again when this
  /// changes, not with every state.
  static PathShift? pick(DriveController c) => c.client.state.pathShift;

  /// The chip with its gap below it, or nothing.
  static Widget slot(DriveController c) {
    BuildProbe.hit('drive.shift');
    final chip = of(c.s, c.client.state.pathShift);
    if (chip == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Padding(padding: const EdgeInsets.only(bottom: 8), child: chip),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      color: Palette.veil.withAlpha(0xE6),
      border: (sliding ? Palette.caution : Palette.auto).withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.swap_horiz_rounded, size: 16, color: sliding ? Palette.caution : Palette.auto),
          const SizedBox(width: Gap.s),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.label.copyWith(fontSize: 13, color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
