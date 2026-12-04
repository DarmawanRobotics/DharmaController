import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// One route in the list: when, and how long.
class RouteRow extends StatelessWidget {
  const RouteRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Palette.auto.withValues(alpha: 0.14) : Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.control),
        side: BorderSide(color: selected ? Palette.auto : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Txt.label.copyWith(fontSize: 15), maxLines: 1),
              const SizedBox(height: 3),
              Text(subtitle, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
