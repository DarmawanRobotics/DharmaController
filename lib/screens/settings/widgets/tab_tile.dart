import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// A section in the column on the left: its icon and name, lit when shown.
class TabTile extends StatelessWidget {
  const TabTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? Palette.auto.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(Shape.control),
        child: InkWell(
          borderRadius: BorderRadius.circular(Shape.control),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(icon, size: 19, color: selected ? Palette.auto : Palette.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: Txt.label.copyWith(
                      fontSize: 14,
                      color: selected ? Palette.text : Palette.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
