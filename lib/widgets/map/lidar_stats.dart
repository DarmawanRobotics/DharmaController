import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';

/// The lidar's point count and rate, small in the corner of the big map.
class LidarStats extends StatelessWidget {
  const LidarStats({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Palette.glass,
          borderRadius: BorderRadius.circular(Shape.control),
          border: Border.all(color: Palette.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.radar_rounded, size: 13, color: Palette.auto),
              const SizedBox(width: 5),
              Text(text, style: Txt.figure.copyWith(fontSize: 11.5, color: Palette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
