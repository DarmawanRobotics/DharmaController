import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// A quiet rounded label in the header.
class HeaderPill extends StatelessWidget {
  const HeaderPill({super.key, required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Palette.tint.withAlpha(0x0D),
        borderRadius: BorderRadius.circular(Shape.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(text, style: Txt.figure.copyWith(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}
