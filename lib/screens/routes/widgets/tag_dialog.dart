import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/confirm_dialog.dart';

/// How the tag form or edit sheet ended: the command it sent and its answer, or the delete asked
/// for ([delete]: the page asks first, then sends `delete_tag`).
class TagOutcome {
  const TagOutcome(this.command, this.args, this.result) : delete = false;
  const TagOutcome.delete() : command = 'delete_tag', args = const {}, result = null, delete = true;

  final String command;
  final Map<String, Object?> args;
  final CommandResult? result;
  final bool delete;
}

/// Sends a tag command and gives the robot's answer.
typedef SendTag = Future<CommandResult> Function(String command, Map<String, Object?> args);

/// Adds a tag ([tag] null: the form, "Tambah tag") or changes one (its edit sheet): Nama, ID
/// (0-586), Ukuran in cm of the black square ("ukur sisi kotak hitam, bukan kertasnya"), "Tag
/// charger (dock)", and the family as the fixed label `tag36h11`. Checked with the robot's rules
/// before anything goes (each error under its field); the family is never asked for or sent.
///
/// The form's Rekam (`record_tag`) is on only while nothing [blocked] it (an active site, the
/// robot localized), and stays off with a spinner, "Mencari tag... maks 10 detik", until the
/// robot answers (up to 90 s). A name declared otherwise is offered to be replaced: "Ganti tag
/// ini?" sends it again with `"replace": true`. The sheet's Simpan sends `edit_tag` with what
/// changed only, and warns that another id or size clears the survey; for an entry without a
/// declaration (id -1) only the name and the dock role. Its Hapus gives the delete back to the
/// page. A refusal stays here in the robot's words; any other answer closes it ([TagOutcome]).
class TagDialog extends StatefulWidget {
  const TagDialog({
    super.key,
    required this.tag,
    required this.tags,
    required this.send,
    required this.t,
    this.prefill,
    this.blocked,
    this.canEdit = true,
    this.canDelete = false,
  });

  /// The tag changed; null for a new one.
  final SiteTag? tag;

  /// The form for an entry without a declaration (id -1): its name and the id in its frame to
  /// start with; recording it declares it and keeps its pose. Null for a new tag.
  final SiteTag? prefill;

  /// The site's tags now, [tag] among them.
  final List<SiteTag> Function() tags;
  final SendTag send;
  final String Function(String key, [Map<String, Object> args]) t;

  /// Why Rekam is off now, in words (no active site, not localized); null while it may record.
  /// The form only.
  final ValueListenable<String?>? blocked;

  /// The robot offers `edit_tag` (Simpan) and `delete_tag` (Hapus).
  final bool canEdit;
  final bool canDelete;

  @override
  State<TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends State<TagDialog> {
  late final SiteTag? _tag = widget.tag;

  /// The entry the form declares, or the tag the sheet changes: the one the others are not.
  late final SiteTag? _self = _tag ?? widget.prefill;

  /// The sheet of an entry without a declaration: only its name and the dock role change.
  late final bool _poseOnly = _tag != null && !_tag.declared;
  late final _name = TextEditingController(text: _self?.name ?? '');
  late final _id = TextEditingController(text: _startId);
  late final _size = TextEditingController(
    text: _tag == null || _poseOnly ? '' : _cmText(_tag.size),
  );
  late bool _dock = _self?.dock ?? false;

  String? _nameError, _idError, _sizeError, _dockError;

  /// The robot's refusal, in its words.
  String? _refusal;

  /// The command went and its answer has not come.
  bool _sending = false;

  String t(String key, [Map<String, Object> args = const {}]) => widget.t(key, args);

  /// The other tags of the site: a name, an id and the dock role are unique among them.
  Iterable<SiteTag> get _others => widget.tags().where((tag) => tag.name != _self?.name);

  /// The id field to start with: the tag's, the one in the frame of an entry to declare, none.
  String get _startId {
    final tag = _tag;
    if (tag != null) return tag.declared ? '${tag.id}' : '';
    final id = widget.prefill?.frameId;
    return id == null ? '' : '$id';
  }

  @override
  void initState() {
    super.initState();
    for (final field in [_name, _id, _size]) {
      field.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _id.dispose();
    _size.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// The tag as typed, checked: its name, id and size in m; null when a rule is broken (each
  /// error is under its field). The sheet of an entry without a declaration checks the name and
  /// the dock role only (its id and size are -1 and 0).
  (String, int, double)? _checked() {
    final name = _name.text;
    final id = TagRules.parseId(_id.text);
    final cm = TagRules.parseCm(_size.text);
    setState(() {
      _nameError = TagRules.nameError(name, _others, t, id: id ?? _self?.frameId);
      _idError = _poseOnly ? null : TagRules.idError(id, _others, t);
      _sizeError = _poseOnly ? null : TagRules.sizeError(cm, t);
      _dockError = TagRules.dockError(_dock, _others, t);
    });
    if (_nameError != null || _idError != null || _sizeError != null || _dockError != null) {
      return null;
    }
    if (_poseOnly) return (name, _tag!.id, _tag.size);
    return (name, id!, TagRules.metres(cm!));
  }

  /// A size in m as the edit sheet's field starts: cm to 0.01, no trailing zeros.
  static String _cmText(double metres) =>
      (metres * 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  /// The edit sheet's changes, as `edit_tag` takes them; empty when nothing changed. A size
  /// counts as changed by 0.01 cm or more (what the field shows); an id or a size that is no
  /// number is a change too (null here), which the rules then refuse.
  Map<String, Object?> get _changes {
    final tag = _tag!;
    final id = TagRules.parseId(_id.text);
    final cm = TagRules.parseCm(_size.text);
    final size = cm == null ? null : TagRules.metres(cm);
    return {
      if (_name.text != tag.name) 'to': _name.text,
      if (!_poseOnly && id != tag.id) 'id': id,
      if (!_poseOnly && (size == null || (size - tag.size).abs() > 0.00006)) 'size': size,
      if (_dock != tag.dock) 'role': _dock ? 'dock' : '',
    };
  }

  /// The sheet's id or size differs from the tag's: Simpan clears its survey.
  bool get _clearsSurvey {
    final changes = _changes;
    return changes.containsKey('id') || changes.containsKey('size');
  }

  Future<void> _record() async {
    final checked = _checked();
    if (checked == null) return;
    final (name, id, size) = checked;
    await _send('record_tag', {'name': name, 'id': id, 'size': size, if (_dock) 'role': 'dock'});
  }

  Future<void> _save() async {
    final tag = _tag!;
    if (_checked() == null) return;
    final changes = _changes;
    if (changes.isEmpty) return;
    await _send('edit_tag', {'name': tag.name, ...changes});
  }

  Future<void> _send(String command, Map<String, Object?> args) async {
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final result = await widget.send(command, args);
    if (!mounted) return;
    if (result.ok || TagRules.keptNotRecorded(result.message)) {
      Navigator.of(context).pop(TagOutcome(command, args, result));
      return;
    }
    setState(() {
      _sending = false;
      _refusal = result.message.isEmpty ? t('failed') : result.message;
    });
    // the name is declared otherwise (another id or size, a pose without declaration): asked,
    // the same tag goes again declared anew
    if (command == 'record_tag' &&
        args['replace'] != true &&
        TagRules.replaceOffered(result.message)) {
      final ok = await confirmAction(
        context,
        title: t('tag_replace_title'),
        body: '${result.message}\n\n${t('tag_replace_body')}',
        action: t('tag_replace'),
        cancel: t('cancel'),
        icon: Icons.swap_horiz_rounded,
        actionKey: const ValueKey('tag-replace-confirm'),
      );
      if (ok && mounted) await _send(command, {...args, 'replace': true});
    }
  }

  @override
  Widget build(BuildContext context) {
    final tag = _tag;
    final blocked = widget.blocked;
    // the answer is awaited here: neither the back key nor a tap beside closes it meanwhile
    return PopScope(canPop: !_sending, child: _dialog(tag, blocked));
  }

  Widget _dialog(SiteTag? tag, ValueListenable<String?>? blocked) {
    final editable = !_sending && (tag == null || widget.canEdit);
    // an entry without a declaration keeps id -1 and size 0 in the sheet: "-"
    final measures = editable && !_poseOnly;
    return AlertDialog(
      backgroundColor: Palette.panel,
      scrollable: true,
      title: Row(
        children: [
          Expanded(
            child: Text(
              t(tag != null ? 'tag_edit' : (widget.prefill == null ? 'tag_add' : 'tag_record_row')),
              style: Txt.title.copyWith(fontSize: 20),
            ),
          ),
          if (tag != null && widget.canDelete)
            OutlinedButton.icon(
              key: const ValueKey('tag-delete'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, Hit.min),
                foregroundColor: Palette.stop,
                side: BorderSide(color: Palette.stop.withValues(alpha: 0.6)),
              ),
              onPressed: _sending ? null : () => Navigator.pop(context, const TagOutcome.delete()),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: Text(t('tag_delete')),
            ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // two rows, so that all of it shows on a handheld's low screen: Nama and ID, then
            // Ukuran and the dock box
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const ValueKey('tag-name'),
                    controller: _name,
                    enabled: editable,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: t('tag_name'),
                      hintText: 'Pintu lobby',
                      errorText: _nameError,
                      errorMaxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(width: Gap.m),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const ValueKey('tag-id'),
                    controller: _id,
                    enabled: measures,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: t('tag_id'),
                      hintText: _poseOnly ? '-' : null,
                      errorText: _idError,
                      errorMaxLines: 3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tag-size'),
                    controller: _size,
                    enabled: measures,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
                    decoration: InputDecoration(
                      labelText: t('tag_size'),
                      hintText: _poseOnly ? '-' : null,
                      helperText: _poseOnly ? null : t('tag_size_help'),
                      helperMaxLines: 2,
                      errorText: _sizeError,
                      errorMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(width: Gap.m),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            key: const ValueKey('tag-dock'),
                            dense: true,
                            minTileHeight: Hit.min,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(t('tag_dock'), style: Txt.body),
                            value: _dock,
                            onChanged: editable
                                ? (dock) => setState(() {
                                    _dock = dock ?? false;
                                    _dockError = null;
                                  })
                                : null,
                          ),
                        ),
                        if (_dockError != null)
                          Text(
                            _dockError!,
                            key: const ValueKey('tag-dock-error'),
                            style: Txt.small.copyWith(color: Palette.stop),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // every tag is tag36h11: shown, never asked for
            Text(
              t('tag_family', {'family': 'tag36h11'}),
              key: const ValueKey('tag-family'),
              style: Txt.small,
            ),
            if (tag == null) ...[
              const SizedBox(height: 4),
              Text(t('tag_aim'), key: const ValueKey('tag-aim'), style: Txt.small),
            ] else if (_poseOnly) ...[
              const SizedBox(height: 4),
              Text(
                t('tag_edit_undeclared'),
                key: const ValueKey('tag-undeclared'),
                style: Txt.small.copyWith(color: Palette.caution),
              ),
            ] else if (widget.canEdit) ...[
              const SizedBox(height: 4),
              // another id or size clears the survey: amber once the sheet has one
              Text(
                t('tag_edit_clears'),
                key: const ValueKey('tag-edit-clears'),
                style: Txt.small.copyWith(color: _clearsSurvey ? Palette.caution : null),
              ),
            ],
            if (_sending) ...[
              const SizedBox(height: 8),
              Row(
                key: const ValueKey('tag-sending'),
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tag == null ? t('tag_looking') : t('tag_asking'),
                      style: Txt.body.copyWith(color: Palette.auto),
                    ),
                  ),
                ],
              ),
            ],
            if (_refusal != null) ...[
              const SizedBox(height: 8),
              Text(
                _refusal!,
                key: const ValueKey('tag-refusal'),
                style: Txt.body.copyWith(color: Palette.stop),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.l),
      actions: [
        Row(
          children: [
            OutlinedButton(
              key: const ValueKey('tag-cancel'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(112, Hit.glove)),
              onPressed: _sending ? null : () => Navigator.pop(context),
              child: Text(t('cancel')),
            ),
            const Spacer(),
            if (tag == null && blocked != null)
              ValueListenableBuilder<String?>(
                valueListenable: blocked,
                builder: (context, why, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (why != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          why,
                          key: const ValueKey('tag-localize-first'),
                          style: Txt.small.copyWith(color: Palette.caution),
                        ),
                      ),
                    _primary(
                      const ValueKey('tag-record'),
                      t('tag_record'),
                      why == null && !_sending ? _record : null,
                      icon: _sending
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fiber_manual_record_rounded, size: 18),
                    ),
                  ],
                ),
              )
            else if (tag != null && widget.canEdit)
              _primary(
                const ValueKey('tag-save'),
                t('save'),
                !_sending && _changes.isNotEmpty ? _save : null,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
              ),
          ],
        ),
      ],
    );
  }

  Widget _primary(Key key, String label, VoidCallback? onPressed, {Widget? icon}) =>
      FilledButton.icon(
        key: key,
        style: FilledButton.styleFrom(minimumSize: const Size(140, Hit.glove)),
        onPressed: onPressed,
        icon: icon,
        label: Text(label),
      );
}
