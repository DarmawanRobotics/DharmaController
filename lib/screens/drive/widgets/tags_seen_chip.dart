import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';
import '../../../widgets/build_probe.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// The tags a camera sees now (the state's `tags_seen`, docs/briefs/tag-record.md), by name only,
/// never an id, frame or family: "Tag: Test" under path shift's chip. Beside it, while the robot
/// offers `localize`, a compact "Lokalisasi tag": tapped, the robot localizes once from a tag in
/// view (not by itself all the time) and its answer shows as a message.
class TagsSeenChip extends StatelessWidget {
  const TagsSeenChip({
    super.key,
    required this.text,
    required this.action,
    this.onLocalize,
    this.busy = false,
  });

  /// "Tag: Test", the names cut short when long.
  final String text;

  /// The button's words, "Lokalisasi tag".
  final String action;

  /// Sends `localize`; null when the robot does not offer it.
  final VoidCallback? onLocalize;

  /// `localize` waits for its answer.
  final bool busy;

  /// The longest run of names the chip shows; the rest is cut short with "…".
  static const maxNames = 28;

  /// [names] as the chip says them: joined, cut short when long.
  static String namesText(List<String> names) {
    final text = names.join(', ');
    return text.length > maxNames ? '${text.substring(0, maxNames - 1)}…' : text;
  }

  /// What of the robot's state and the screen the chip shows: the drive screen builds it again
  /// when this changes, not with every state.
  static Object? pick(DriveController c) =>
      (c.client.state.tagsSeen.join('\n'), c.offersTagLocalize, c.busy.contains('localize'));

  /// The chip with its gap below it, or nothing while no tag is in view.
  static Widget slot(DriveController c) {
    BuildProbe.hit('drive.tags-seen');
    final names = c.client.state.tagsSeen;
    if (names.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TagsSeenChip(
        key: const ValueKey('tags-seen'),
        text: c.s.t('tags_seen', {'names': namesText(names)}),
        action: c.s.t('tag_localize'),
        onLocalize: c.offersTagLocalize ? c.localizeFromTag : null,
        busy: c.busy.contains('localize'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onLocalize = this.onLocalize;
    return Glass(
      color: Palette.veil.withAlpha(0xE6),
      border: Palette.auto.withValues(alpha: 0.5),
      padding: EdgeInsets.fromLTRB(12, 2, onLocalize == null ? 12 : 4, 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_2_rounded, size: 16, color: Palette.auto),
          const SizedBox(width: Gap.s),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Txt.label.copyWith(
                  fontSize: 13,
                  color: Palette.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (onLocalize != null) ...[
            const SizedBox(width: Gap.s),
            TextButton.icon(
              key: const ValueKey('tags-seen-localize'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: busy ? null : onLocalize,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 16),
              label: Text(action, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ],
      ),
    );
  }
}
