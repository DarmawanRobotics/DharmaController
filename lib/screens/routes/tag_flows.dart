import 'package:material_ui/material_ui.dart';

import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/select.dart';
import '../../widgets/toast.dart';
import 'routes_screen.dart';
import 'widgets/tag_dialog.dart';
import 'widgets/tag_list.dart';

/// What the sites page does with the active site's tags (docs/briefs/tag-record.md): add one
/// (`record_tag`, answered within 70 s), change or delete one (`edit_tag`, `delete_tag`, after a
/// confirmation), and record one again when the robot kept it unrecorded. The robot's words are
/// shown as they are: a success, a warning with "Rekam ulang", or a refusal.
mixin TagFlows on State<RoutesScreen> {
  /// Interface text.
  String t(String key, [Map<String, Object> args = const {}]);

  /// A message over the page.
  void show(Toast toast);

  /// What the last tag command said.
  TagNotice? tagNotice;

  /// The tag command the page runs (`record_tag` for "Rekam ulang", `delete_tag`); null when none.
  String? tagRunning;

  TeleopClient get _client => widget.services.client;

  bool _offers(String command) => _client.welcome?.has(command) ?? false;

  /// The active site's tag list; null when the robot neither says its tags nor offers a tag
  /// command. [enabled]: no other action of the page runs.
  Widget? tagList({required bool enabled}) {
    final tags = _client.state.siteTags;
    final record = _offers('record_tag');
    final change = _offers('edit_tag') || _offers('delete_tag');
    if (tags == null && !record && !change) return null;
    return TagList(
      tags: tags,
      t: t,
      onAdd: record ? addTag : null,
      onTag: change ? editTag : null,
      onRerecord: record ? rerecord : null,
      looking: tagRunning == 'record_tag',
      enabled: enabled && tagRunning == null,
      notice: tagNotice,
    );
  }

  /// Sends [command]: `record_tag` waits up to 70 s for its answer.
  Future<CommandResult> _send(String command, Map<String, Object?> args) => widget.onRun(
    command,
    args: args,
    label: t(command == 'record_tag' ? 'tag_record' : 'tag_title'),
    quiet: true,
    timeout: command == 'record_tag' ? TagRules.recordWait : null,
  );

  /// The form: a new tag, recorded with Rekam while the robot is localized.
  Future<void> addTag() async {
    final localized = Selected(_client, () => _client.state.localized);
    final outcome = await showDialog<TagOutcome>(
      context: context,
      builder: (context) => TagDialog(
        key: const ValueKey('tag-form'),
        tag: null,
        tags: () => _client.state.siteTags ?? const [],
        send: _send,
        t: t,
        localized: localized,
      ),
    );
    localized.dispose();
    if (outcome == null || !mounted) return;
    _answered(outcome);
  }

  /// The edit sheet of [tag]: its changes go with `edit_tag`; Hapus asks first.
  Future<void> editTag(SiteTag tag) async {
    final outcome = await showDialog<TagOutcome>(
      context: context,
      builder: (context) => TagDialog(
        key: const ValueKey('tag-sheet'),
        tag: tag,
        tags: () => _client.state.siteTags ?? const [],
        send: _send,
        t: t,
        canEdit: _offers('edit_tag'),
        canDelete: _offers('delete_tag'),
      ),
    );
    if (outcome == null || !mounted) return;
    if (outcome.delete) {
      await deleteTag(tag);
      return;
    }
    _answered(outcome, tag: tag);
  }

  /// "Rekam ulang": the same `record_tag` again.
  Future<void> rerecord(Map<String, Object?> args) async {
    if (tagRunning != null) return;
    setState(() => tagRunning = 'record_tag');
    final result = await _send('record_tag', args);
    if (!mounted) return;
    setState(() => tagRunning = null);
    _answered(TagOutcome('record_tag', args, result));
  }

  /// Asks "Hapus tag `name`?", then sends `delete_tag`.
  Future<void> deleteTag(SiteTag tag) async {
    if (tagRunning != null) return;
    final ok = await confirmAction(
      context,
      title: t('tag_delete_title', {'name': tag.name}),
      body: t('tag_delete_body'),
      action: t('tag_delete'),
      cancel: t('cancel'),
      destructive: true,
      icon: Icons.delete_outline_rounded,
      actionKey: const ValueKey('tag-delete-confirm'),
    );
    if (!ok || !mounted) return;
    setState(() => tagRunning = 'delete_tag');
    final result = await _send('delete_tag', {'name': tag.name});
    if (!mounted) return;
    setState(() => tagRunning = null);
    if (!result.ok) {
      _say(TagNotice(_words(result), TagNoticeKind.refused));
      return;
    }
    setState(() => tagNotice = null);
    show(
      Toast(t('tag_deleted', {'name': tag.name}), color: Palette.ok, icon: Icons.delete_rounded),
    );
  }

  /// The robot's answer to a `record_tag` or an `edit_tag` of [tag]: a warning with the
  /// `record_tag` that records the tag again (kept but not recorded; changed, no longer
  /// surveyed), a success, or a refusal; each in the robot's words.
  void _answered(TagOutcome outcome, {SiteTag? tag}) {
    final result = outcome.result!;
    final message = result.message;
    final args = outcome.args;
    if (outcome.command == 'record_tag' && TagRules.keptNotRecorded(message)) {
      _say(TagNotice(message, TagNoticeKind.warning, rerecord: args));
    } else if (outcome.command == 'edit_tag' &&
        result.ok &&
        tag != null &&
        TagRules.notSurveyedAnyMore(message)) {
      final rerecord = {
        'name': args['to'] ?? tag.name,
        'id': args['id'] ?? tag.id,
        'size': args['size'] ?? tag.size,
      };
      _say(TagNotice(message, TagNoticeKind.warning, rerecord: rerecord));
    } else if (result.ok) {
      final fallback = outcome.command == 'record_tag' ? 'tag_recorded' : 'tag_changed';
      _say(TagNotice(message.isEmpty ? t(fallback) : message, TagNoticeKind.ok));
    } else {
      _say(TagNotice(_words(result), TagNoticeKind.refused));
    }
  }

  /// A refusal as the robot words it.
  String _words(CommandResult result) => result.message.isEmpty ? t('failed') : result.message;

  /// [notice] in the tag list and in a message over the page.
  void _say(TagNotice notice) {
    setState(() => tagNotice = notice);
    final (color, icon) = switch (notice.kind) {
      TagNoticeKind.ok => (Palette.ok, Icons.check_circle_rounded),
      TagNoticeKind.warning => (Palette.caution, Icons.warning_amber_rounded),
      TagNoticeKind.refused => (Palette.stop, Icons.error_rounded),
    };
    show(Toast(notice.text, color: color, icon: icon));
  }
}
