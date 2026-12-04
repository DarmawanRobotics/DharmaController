import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Something the robot reports, shown over the picture: a dark pill without an edge (it is not
/// a button; one that opens a page ends in a chevron).
class InfoBadge extends StatelessWidget {
  const InfoBadge({super.key, required this.icon, required this.text, Color? color, this.onTap})
    : _color = color;

  final IconData icon;
  final String text;
  Color get color => _color ?? Palette.text;
  final Color? _color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 9, 4),
      decoration: BoxDecoration(
        color: Palette.shade.withAlpha(0xB3),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(text, style: Txt.label.copyWith(fontSize: 12, color: color)),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 15, color: color.withValues(alpha: 0.7)),
          ],
        ],
      ),
    );
    if (onTap == null) return badge;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: badge);
  }
}
