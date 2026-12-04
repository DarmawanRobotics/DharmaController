import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// A fact under the robot's name: its address, battery, who drives it.
class RobotFact extends StatelessWidget {
  const RobotFact({super.key, required this.icon, required this.text, this._color});

  final IconData icon;
  final String text;
  Color get color => _color ?? Palette.text;
  final Color? _color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
      decoration: BoxDecoration(
        color: Palette.tint.withAlpha(0x12),
        borderRadius: BorderRadius.circular(Shape.chip),
        border: Border.all(color: Palette.tint.withAlpha(0x14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color.withValues(alpha: 0.75)),
          const SizedBox(width: 6),
          Text(text, style: Txt.figure.copyWith(fontSize: 13, color: color)),
        ],
      ),
    );
  }
}

/// The robot's battery as a little gauge and its percentage.
class BatteryFact extends StatelessWidget {
  const BatteryFact({super.key, required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    final color = percent < 20 ? Palette.stop : (percent < 35 ? Palette.caution : Palette.ok);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 11, 5),
      decoration: BoxDecoration(
        color: Palette.tint.withAlpha(0x12),
        borderRadius: BorderRadius.circular(Shape.chip),
        border: Border.all(color: Palette.tint.withAlpha(0x14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 10,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: Palette.muted, width: 1.2),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: (percent / 100).clamp(0.05, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text('${percent.round()}%', style: Txt.figure.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}
