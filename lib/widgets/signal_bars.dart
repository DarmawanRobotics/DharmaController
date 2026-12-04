import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Three rising bars for link quality (0..3 lit).
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.level, required this.color});

  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 3.5,
            height: 6.0 + i * 4,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: i < level ? color : Palette.line,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
      ],
    );
  }
}
