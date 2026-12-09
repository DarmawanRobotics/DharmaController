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

/// The active site's tags under its tools: the title and "Tambah tag", the tags a camera sees now
/// with "Lokalisasi tag", the tag the robot is localized from, why recording waits, what the last
/// tag command said, then one row per tag (name, id, size in cm, the Dock badge, "Terekam" with
/// its x, y or "Belum direkam", and "Rekam ulang"; "-" for the id and the size of an entry
/// without a declaration, and "Rekam tag" to declare it). A row tapped opens its edit sheet.
/// While a tag is being looked for, a spinner says so and every control here is off.
class TagList extends StatelessWidget {
  const TagList({
    super.key,
    required this.tags,
    required this.t,
    this.onAdd,
    this.onTag,
    this.onRerecord,
    this.onRerecordTag,
    this.onDeclare,
    this.blocked,
    this.seen = const [],
    this.onLocalize,
    this.localizing = false,
    this.source,
    this.looking = false,
    this.enabled = true,
    this.notice,
  });

  /// The site's tags; null until the first `tags` of the session.
  final List<SiteTag>? tags;
  final String Function(String key, [Map<String, Object> args]) t;

  /// Opens the add form; null when the robot does not offer `record_tag`.
  final VoidCallback? onAdd;

  /// Opens a tag's edit sheet; null when the robot offers neither `edit_tag` nor `delete_tag`.
  final void Function(SiteTag tag)? onTag;

  /// Sends the notice's `record_tag` again; null when the robot does not offer it.
  final void Function(Map<String, Object?> args)? onRerecord;

  /// A row's "Rekam ulang": the tag recorded anew (`"replace": true`).
  final void Function(SiteTag tag)? onRerecordTag;

  /// A row's "Rekam tag" for an entry without a declaration: the form with its name and id.
  final void Function(SiteTag tag)? onDeclare;

  /// Why a tag cannot be recorded now (no active site, not localized); null when it can.
  final String? blocked;

  /// The names of the tags a camera sees now (`tags_seen`).
  final List<String> seen;

  /// "Lokalisasi tag": the robot localizes once from a tag in view; null when not offered.
  final VoidCallback? onLocalize;

  /// "Lokalisasi tag" runs.
  final bool localizing;

  /// The name of the tag the robot is localized from; null when it is not localized from one.
  final String? source;

  /// "Rekam ulang" runs: the robot looks for the tag.
  final bool looking;

  /// Nothing else runs on the page.
  final bool enabled;
  final TagNotice? notice;

  @override
  Widget build(BuildContext context) {
    final tags = this.tags;
    final free = enabled && !looking && !localizing;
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
        if (seen.isNotEmpty) _seen(free),
        if (source case final source?)
          _line(t('tag_source', {'name': source}), Palette.ok, key: const ValueKey('tag-source')),
        if (blocked case final blocked? when onAdd != null)
          _line(blocked, Palette.caution, key: const ValueKey('tag-blocked')),
        if (looking)
          _line(t('tag_looking'), Palette.auto, spinner: true, key: const ValueKey('tag-looking')),
        if (!looking && notice != null) _notice(notice!, free),
        if (tags == null)
          Padding(
            key: const ValueKey('tag-unknown'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(t('tag_unknown'), style: Txt.small),
          )
        else if (tags.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(t('tag_none'), style: Txt.small),
          ),
        if (tags != null)
          for (final tag in tags) ...[_row(tag, free), const SizedBox(height: 6)],
      ],
    );
  }

  /// The tags in view by name, and "Lokalisasi tag" beside them when offered.
  Widget _seen(bool free) {
    final onLocalize = this.onLocalize;
    return Padding(
      key: const ValueKey('tag-seen'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(Icons.visibility_rounded, size: 16, color: Palette.auto),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t('tag_seen_line', {'names': seen.join(', ')}),
              style: Txt.body.copyWith(color: Palette.auto),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onLocalize != null) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const ValueKey('tag-localize'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, Hit.min)),
              onPressed: free ? onLocalize : null,
              icon: localizing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 18),
              label: Text(t('tag_localize')),
            ),
          ],
        ],
      ),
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
        _line(notice.text, color, rows: 4, key: const ValueKey('tag-notice')),
        if (rerecord != null && onRerecord != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              key: const ValueKey('tag-rerecord'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, Hit.min)),
              onPressed: free && blocked == null ? () => onRerecord(rerecord) : null,
              icon: const Icon(Icons.fiber_manual_record_rounded, size: 18),
              label: Text(t('tag_rerecord')),
            ),
          ),
      ],
    );
  }

  /// A metre figure as the list shows it: two decimals.
  static String _m(double value) => value.toStringAsFixed(2);

  Widget _row(SiteTag tag, bool free) {
    final onTag = this.onTag;
    final declared = tag.declared;
    final x = tag.x, y = tag.y;
    final status = tag.surveyed
        ? (
            x != null && y != null
                ? t('tag_surveyed_at', {'x': _m(x), 'y': _m(y)})
                : t('tag_saved'),
            Palette.ok,
            Icons.check_circle_rounded,
          )
        : (t('tag_not_recorded'), Palette.caution, Icons.radio_button_unchecked_rounded);
    final inView = seen.contains(tag.name);
    // a declared tag is recorded anew; an entry without a declaration is declared by recording
    final action = declared ? onRerecordTag : onDeclare;
    return Material(
      color: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.control),
        side: BorderSide(color: inView ? Palette.auto : Palette.line),
      ),
      child: InkWell(
        key: ValueKey('tag-${tag.name}'),
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: onTag == null || !free ? null : () => onTag(tag),
        child: Container(
          constraints: const BoxConstraints(minHeight: Hit.min + 4),
          padding: const EdgeInsets.fromLTRB(Gap.m, 6, Gap.s, 6),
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
                        if (inView) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.visibility_rounded,
                            key: ValueKey('tag-in-view-${tag.name}'),
                            size: 16,
                            color: Palette.auto,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t('tag_facts', {
                        'id': declared ? tag.id : '-',
                        'cm': declared ? TagRules.cm(tag.size) : '-',
                      }),
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(status.$3, size: 14, color: status.$2),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            status.$1,
                            key: ValueKey('tag-status-${tag.name}'),
                            style: Txt.small.copyWith(color: status.$2),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: ValueKey('tag-${declared ? 'rerecord' : 'declare'}-${tag.name}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, Hit.min),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  // recording anew waits for an active site and a localized robot; the form says
                  // itself why it waits
                  onPressed: free && (!declared || blocked == null) ? () => action(tag) : null,
                  icon: const Icon(Icons.fiber_manual_record_rounded, size: 16),
                  label: Text(t(declared ? 'tag_rerecord' : 'tag_record_row')),
                ),
              ],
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
