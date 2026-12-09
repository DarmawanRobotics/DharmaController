import 'dart:async';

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
/// (`record_tag`, answered within 90 s after "running"), change or delete one (`edit_tag`,
/// `delete_tag`, after a confirmation), record one anew (a row's "Rekam ulang", `"replace":
/// true`) or again when the robot kept it unrecorded, declare an entry without a declaration
/// (its "Rekam tag"), and localize once from a tag in view ("Lokalisasi tag", `localize`). The
/// robot's words are shown as they are: a success, a warning with "Rekam ulang", or a refusal.
mixin TagFlows on State<RoutesScreen> {
  /// Interface text.
  String t(String key, [Map<String, Object> args = const {}]);

  /// A message over the page.
  void show(Toast toast);

  /// What the last tag command said.
  TagNotice? tagNotice;

  /// The tag command the page runs (`record_tag` for "Rekam ulang", `delete_tag`, `localize`);
  /// null when none.
  String? tagRunning;

  /// The tag the last `record_tag` saved, from its answer's `data`: shown in its row until the
  /// state's `tags` says it surveyed (within 2 s), at most [_freshFor].
  SiteTag? _fresh;
  Timer? _freshTimer;
  static const _freshFor = Duration(seconds: 5);

  TeleopClient get _client => widget.services.client;

  bool _offers(String command) => _client.welcome?.has(command) ?? false;

  /// The robot offers the tag page: `record_tag`, `edit_tag` and `delete_tag` together.
  bool get _tagsOffered => _offers('record_tag') && _offers('edit_tag') && _offers('delete_tag');

  /// Forgets what the page kept of the last site's tags (another site is active).
  void forgetTags() {
    tagNotice = null;
    _freshTimer?.cancel();
    _fresh = null;
  }

  @override
  void dispose() {
    _freshTimer?.cancel();
    super.dispose();
  }

  /// Why a tag cannot be recorded now, in words: no active site, the robot not localized; null
  /// when it can (the robot still refuses an uncertain localization in its words).
  String? _recordBlocked() {
    final state = _client.state;
    if ((state.site ?? '').isEmpty) return t('tag_no_site');
    if (!state.localized) return t('tag_localize_first');
    return null;
  }

  /// The state's tags with the one the last `record_tag` saved, until the state says it.
  List<SiteTag>? _shown(List<SiteTag>? tags) {
    final fresh = _fresh;
    if (tags == null || fresh == null) return tags;
    final i = tags.indexWhere((tag) => tag.name == fresh.name);
    if (i >= 0 && tags[i].surveyed) return tags;
    final out = [...tags];
    if (i >= 0) {
      out[i] = fresh;
    } else {
      out
        ..add(fresh)
        ..sort((a, b) => a.name.compareTo(b.name));
    }
    return out;
  }

  /// The active site's tag list; null when the robot does not offer the tag commands.
  /// [enabled]: no other action of the page runs.
  Widget? tagList({required bool enabled}) {
    if (!_tagsOffered) return null;
    final state = _client.state;
    final source = state.localizationTagName;
    return TagList(
      tags: _shown(state.siteTags),
      t: t,
      onAdd: addTag,
      onTag: editTag,
      onRerecord: rerecord,
      onRerecordTag: rerecordTag,
      onDeclare: declareTag,
      blocked: _recordBlocked(),
      seen: state.tagsSeen,
      onLocalize: _offers('localize') ? localizeFromTag : null,
      localizing: tagRunning == 'localize',
      source: source,
      looking: tagRunning == 'record_tag',
      enabled: enabled && tagRunning == null,
      notice: tagNotice,
    );
  }

  /// Sends [command]: `record_tag` waits up to 90 s for its answer.
  Future<CommandResult> _send(String command, Map<String, Object?> args) {
    // what was saved last is the state's again once anything else changes the tags
    _freshTimer?.cancel();
    _fresh = null;
    return widget.onRun(
      command,
      args: args,
      label: t(command == 'record_tag' ? 'tag_record' : 'tag_title'),
      quiet: true,
      timeout: command == 'record_tag' ? TagRules.recordWait : null,
    );
  }

  /// The form: a new tag, or with [prefill] an entry without a declaration (its name and the id
  /// in its frame), recorded with Rekam while the robot is localized on an active site.
  Future<void> addTag({SiteTag? prefill}) async {
    final blocked = Selected(_client, _recordBlocked);
    final outcome = await showDialog<TagOutcome>(
      context: context,
      builder: (context) => TagDialog(
        key: const ValueKey('tag-form'),
        tag: null,
        prefill: prefill,
        tags: () => _client.state.siteTags ?? const [],
        send: _send,
        t: t,
        blocked: blocked,
      ),
    );
    blocked.dispose();
    if (outcome == null || !mounted) return;
    _answered(outcome);
  }

  /// "Rekam tag" of an entry without a declaration: the form with its name and its frame's id.
  Future<void> declareTag(SiteTag tag) => addTag(prefill: tag);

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

  /// A row's "Rekam ulang": `record_tag` with the tag's name, id and size, declared anew
  /// (`"replace": true`, its old pose cleared first). A surveyed tag asks first.
  Future<void> rerecordTag(SiteTag tag) async {
    if (tagRunning != null) return;
    if (tag.surveyed) {
      final ok = await confirmAction(
        context,
        title: t('tag_rerecord_title'),
        body: t('tag_rerecord_body', {'name': tag.name}),
        action: t('tag_rerecord'),
        cancel: t('cancel'),
        icon: Icons.fiber_manual_record_rounded,
        actionKey: const ValueKey('tag-rerecord-confirm'),
      );
      if (!ok || !mounted) return;
    }
    await rerecord({
      'name': tag.name,
      'id': tag.id,
      'size': tag.size,
      // declared anew: the charger's tag stays the charger's
      if (tag.dock) 'role': 'dock',
      'replace': true,
    });
  }

  /// "Rekam ulang" of a notice: the same `record_tag` again.
  Future<void> rerecord(Map<String, Object?> args) async {
    if (tagRunning != null) return;
    setState(() => tagRunning = 'record_tag');
    final result = await _send('record_tag', args);
    if (!mounted) return;
    setState(() => tagRunning = null);
    _answered(TagOutcome('record_tag', args, result));
  }

  /// "Lokalisasi tag": `localize` without arguments, the robot localizes once from the most
  /// precise known tag in view; its answer as it says it.
  Future<void> localizeFromTag() async {
    if (tagRunning != null) return;
    setState(() => tagRunning = 'localize');
    final result = await widget.onRun('localize', label: t('tag_localize'), quiet: true);
    if (!mounted) return;
    setState(() => tagRunning = null);
    if (result.cancelled) return;
    _say(
      result.ok
          ? TagNotice(result.message.isEmpty ? t('localized') : result.message, TagNoticeKind.ok)
          : TagNotice(_words(result), TagNoticeKind.refused),
    );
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
  /// surveyed), a success, a name declared otherwise (asked, then declared anew), or a refusal;
  /// each in the robot's words.
  void _answered(TagOutcome outcome, {SiteTag? tag}) {
    final result = outcome.result!;
    final message = result.message;
    final args = outcome.args;
    if (outcome.command == 'record_tag' && TagRules.keptNotRecorded(message)) {
      // its previous pose kept, the robot localized from it: replace clears the pose, then once
      // localized again without it the tag records
      final again = TagRules.localizedFromIt(message) && message.contains(' previous pose stays')
          ? {...args, 'replace': true}
          : args;
      _say(TagNotice(message, TagNoticeKind.warning, rerecord: again));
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
      if (outcome.command == 'record_tag') _keep(result.data);
      _say(TagNotice(message.isEmpty ? t(fallback) : message, TagNoticeKind.ok));
    } else if (outcome.command == 'record_tag' &&
        args['replace'] != true &&
        TagRules.replaceOffered(message)) {
      _say(TagNotice(message, TagNoticeKind.refused));
      unawaited(_offerReplace(args, message));
    } else {
      _say(TagNotice(_words(result), TagNoticeKind.refused));
    }
  }

  /// "Ganti tag ini?" for a name declared otherwise: yes sends the same `record_tag` declared
  /// anew (`"replace": true`).
  Future<void> _offerReplace(Map<String, Object?> args, String message) async {
    final ok = await confirmAction(
      context,
      title: t('tag_replace_title'),
      body: '$message\n\n${t('tag_replace_body')}',
      action: t('tag_replace'),
      cancel: t('cancel'),
      icon: Icons.swap_horiz_rounded,
      actionKey: const ValueKey('tag-replace-confirm'),
    );
    if (ok && mounted) await rerecord({...args, 'replace': true});
  }

  /// The tag a `record_tag` saved ([data], of the active site): its row shows it at once.
  void _keep(Object? data) {
    final tag = SiteTag.fromJson(data);
    final site = data is Map ? data['site'] : null;
    if (tag == null || (site is String && site != _client.state.site)) return;
    _freshTimer?.cancel();
    setState(() => _fresh = tag);
    _freshTimer = Timer(_freshFor, () {
      if (mounted) setState(() => _fresh = null);
    });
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
