import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import 'site_header.dart';

/// How the last tag command here ended, as the tag list says it.
enum TagNoticeKind { ok, warning, refused }

/// What the last tag command here left to say: the robot's words, and for a tag kept but not
/// recorded (or no longer surveyed) the way to record it again.
class TagNotice {
  const TagNotice(this.text, this.kind, {this.rerecord});

  final String text;
  final TagNoticeKind kind;

  /// The `record_tag` arguments "Rekam ulang" sends; null: no such button.
  final Map<String, Object?>? rerecord;
}

/// The active site's tags under its tools: the title and "Tambah tag", what the last tag command
/// said, then one row per tag (name, id, size in cm, the Dock badge, saved or not recorded).
/// A row tapped opens its edit sheet. While a tag is being looked for, a spinner says so and
/// every control here is off.
class TagList extends StatelessWidget {
  const TagList({
    super.key,
    required this.tags,
    required this.t,
    this.onAdd,
    this.onTag,
    this.onRerecord,
    this.looking = false,
    this.enabled = true,
    this.notice,
  });

  /// The site's tags; null while the robot does not say.
  final List<SiteTag>? tags;
  final String Function(String key, [Map<String, Object> args]) t;

  /// Opens the add form; null when the robot does not offer `record_tag`.
  final VoidCallback? onAdd;

  /// Opens a tag's edit sheet; null when the robot offers neither `edit_tag` nor `delete_tag`.
  final void Function(SiteTag tag)? onTag;

  /// Sends the notice's `record_tag` again; null when the robot does not offer it.
  final void Function(Map<String, Object?> args)? onRerecord;

  /// "Rekam ulang" runs: the robot looks for the tag.
  final bool looking;

  /// Nothing else runs on the page.
  final bool enabled;
  final TagNotice? notice;

  @override
  Widget build(BuildContext context) {
    final tags = this.tags;
    final free = enabled && !looking;
    final onAdd = this.onAdd;
    return Column(
      key: const ValueKey('tag-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Row(
          children: [
            Icon(Icons.qr_code_2_rounded, size: 20, color: Palette.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(t('tag_title'), style: Txt.title.copyWith(fontSize: 17))),
            if (onAdd != null)
              OutlinedButton.icon(
                key: const ValueKey('tag-add'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, Hit.min)),
                onPressed: free ? onAdd : null,
                icon: const Icon(Icons.add_rounded),
                label: Text(t('tag_add')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (looking)
          _line(t('tag_looking'), Palette.auto, spinner: true, key: const ValueKey('tag-looking')),
        if (!looking && notice != null) _notice(notice!, free),
        if (tags != null && tags.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(t('tag_none'), style: Txt.small),
          ),
        if (tags != null)
          for (final tag in tags) ...[_row(tag, free), const SizedBox(height: 6)],
      ],
    );
  }

  Widget _notice(TagNotice notice, bool free) {
    final color = switch (notice.kind) {
      TagNoticeKind.ok => Palette.ok,
      TagNoticeKind.warning => Palette.caution,
      TagNoticeKind.refused => Palette.stop,
    };
    final rerecord = notice.rerecord;
    final onRerecord = this.onRerecord;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _line(notice.text, color, rows: 3, key: const ValueKey('tag-notice')),
        if (rerecord != null && onRerecord != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              key: const ValueKey('tag-rerecord'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, Hit.min)),
              onPressed: free ? () => onRerecord(rerecord) : null,
              icon: const Icon(Icons.fiber_manual_record_rounded, size: 18),
              label: Text(t('tag_rerecord')),
            ),
          ),
      ],
    );
  }

  Widget _row(SiteTag tag, bool free) {
    final onTag = this.onTag;
    final status = tag.surveyed
        ? (t('tag_saved'), Palette.ok, Icons.check_circle_rounded)
        : (t('tag_not_recorded'), Palette.caution, Icons.radio_button_unchecked_rounded);
    return Material(
      color: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.control),
        side: BorderSide(color: Palette.line),
      ),
      child: InkWell(
        key: ValueKey('tag-${tag.name}'),
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: onTag == null || !free ? null : () => onTag(tag),
        child: Container(
          constraints: const BoxConstraints(minHeight: Hit.min + 4),
          padding: const EdgeInsets.fromLTRB(Gap.m, 6, Gap.m, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            tag.name,
                            style: Txt.label.copyWith(fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (tag.dock) ...[
                          const SizedBox(width: 6),
                          SitePlate(
                            key: ValueKey('tag-dock-${tag.name}'),
                            text: t('tag_dock_badge'),
                            color: Palette.remote,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t('tag_facts', {'id': tag.id, 'cm': TagRules.cm(tag.size)}),
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(status.$3, size: 16, color: status.$2),
              const SizedBox(width: 4),
              Text(
                status.$1,
                key: ValueKey('tag-status-${tag.name}'),
                style: Txt.small.copyWith(color: status.$2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(String text, Color color, {Key? key, bool spinner = false, int rows = 2}) => Padding(
    key: key,
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        if (spinner)
          const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
        else
          Icon(Icons.info_outline_rounded, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Txt.body.copyWith(color: color),
            maxLines: rows,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}
