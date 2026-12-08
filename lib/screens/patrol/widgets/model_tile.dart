import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// One model the robot can inspect with, a glove high at least; tap to switch to it.
class ModelTile extends StatelessWidget {
  const ModelTile({
    super.key,
    required this.name,
    required this.note,
    required this.active,
    required this.working,
    required this.onTap,
  });

  final String name;
  final String note;
  final bool active;

  /// Switching to it, or the robot is loading it.
  final bool working;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.control),
        side: BorderSide(color: active ? Palette.ok : Palette.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Hit.glove),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  active ? Icons.check_circle_rounded : Icons.memory_rounded,
                  color: active ? Palette.ok : Palette.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Txt.label.copyWith(fontSize: 15),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(note, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                if (working)
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Palette.auto),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
