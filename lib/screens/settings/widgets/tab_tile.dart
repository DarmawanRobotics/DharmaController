import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// A section in the column on the left: its icon and name, lit when shown; 52 high, for a thumb
/// in a glove, or a finger's 48 and closer to the next when [compact] (a short screen).
class TabTile extends StatelessWidget {
  const TabTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 0 : Gap.xs),
      child: Material(
        color: selected ? Palette.auto.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(Shape.control),
        child: InkWell(
          borderRadius: BorderRadius.circular(Shape.control),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.m, vertical: compact ? 13 : 15),
            child: Row(
              children: [
                Icon(icon, size: 22, color: selected ? Palette.auto : Palette.muted),
                const SizedBox(width: Gap.m),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.label.copyWith(
                      fontSize: 15,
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
