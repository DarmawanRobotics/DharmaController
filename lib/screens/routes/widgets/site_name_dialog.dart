import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';

/// Asks for a name the robot keeps (a route's or a site's): what is typed turns lowercase and its
/// spaces into `_`, and the name is saved only when it keeps the rule, is not taken and is not the
/// one it had. Cancel on the left and the action on the right, apart, both a glove high. Gives the
/// name back, or null when cancelled.
class NameDialog extends StatefulWidget {
  const NameDialog({
    super.key,
    required this.title,
    required this.name,
    required this.hint,
    required this.valid,
    required this.invalid,
    required this.action,
    required this.cancel,
    this.helper,
    this.note,
    this.taken = const {},
    this.takenText = '',
    this.dropCsv = false,
    this.fieldKey,
    this.saveKey,
  });

  final String title;

  /// The name it has now, or empty to start blank.
  final String name;
  final String hint;

  /// What is typed as the name to save, or null when it breaks the rule.
  final String? Function(String text) valid;

  /// Says that what is typed breaks the rule.
  final String invalid;
  final String action;
  final String cancel;

  /// Under the field while what is typed keeps the rule.
  final String? helper;

  /// Under the field always (the rule).
  final String? note;

  /// Names already in use, and what is said of one.
  final Set<String> taken;
  final String takenText;

  /// A trailing `.csv` goes as it is typed (the robot adds it to a route's file).
  final bool dropCsv;
  final Key? fieldKey;
  final Key? saveKey;

  /// The longest name the robot takes.
  static const maxLength = 48;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final _text = TextEditingController(text: widget.name);

  /// The name to save: valid, not taken, and not the one it has.
  String? get _name {
    final name = widget.valid(_text.text);
    if (name == null || name == widget.name || widget.taken.contains(name)) return null;
    return name;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name;
    if (name != null) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final text = _text.text;
    final name = widget.valid(text);
    final error = text.isEmpty
        ? null
        : (name == null ? widget.invalid : (widget.taken.contains(name) ? widget.takenText : null));
    final note = widget.note;
    return AlertDialog(
      backgroundColor: Palette.panel,
      scrollable: true,
      title: Text(widget.title, style: Txt.title.copyWith(fontSize: 20)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: widget.fieldKey,
              controller: _text,
              autofocus: true,
              maxLength: NameDialog.maxLength,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              inputFormatters: [_NameFormatter(dropCsv: widget.dropCsv)],
              decoration: InputDecoration(
                hintText: widget.hint,
                helperText: error == null ? widget.helper : null,
                errorText: error,
                // the whole rule: why a name is refused is at its end
                helperMaxLines: 2,
                errorMaxLines: 2,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
            if (note != null) ...[const SizedBox(height: 6), Text(note, style: Txt.small)],
          ],
        ),
      ),
      actions: [
        Row(
          children: [
            OutlinedButton(
              key: const ValueKey('name-cancel'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(112, Hit.glove)),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(widget.cancel),
            ),
            const Spacer(),
            FilledButton(
              key: widget.saveKey,
              style: FilledButton.styleFrom(minimumSize: const Size(140, Hit.glove)),
              onPressed: _name == null ? null : _save,
              child: Text(widget.action),
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks for a site's name, new ([name] empty) or in place of [name]: the rule shows under the
/// field, and a name the robot already has is refused ([taken], from `list_sites`).
class SiteNameDialog extends StatelessWidget {
  const SiteNameDialog({
    super.key,
    required this.title,
    required this.name,
    required this.taken,
    required this.action,
    required this.t,
  });

  final String title;
  final String name;
  final Set<String> taken;
  final String action;
  final String Function(String key) t;

  /// [text] as a site name the robot takes, or null when it breaks the rule.
  static String? valid(String text) {
    final name = normalizeSiteName(text);
    return siteNameRule.hasMatch(name) ? name : null;
  }

  @override
  Widget build(BuildContext context) => NameDialog(
    title: title,
    name: name,
    hint: t('site_name_hint'),
    valid: valid,
    invalid: t('site_name_invalid'),
    note: t('route_name_rule'),
    taken: taken,
    takenText: t('site_name_taken'),
    action: action,
    cancel: t('cancel'),
    fieldKey: const ValueKey('site-name'),
    saveKey: const ValueKey('site-name-save'),
  );
}

/// Lowercase, a space becomes `_`, and with [dropCsv] a `.csv` at the end goes: a name as the
/// robot keeps it.
class _NameFormatter extends TextInputFormatter {
  _NameFormatter({required this.dropCsv});

  final bool dropCsv;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var text = newValue.text.toLowerCase().replaceAll(' ', '_');
    if (dropCsv && text.endsWith('.csv')) text = text.substring(0, text.length - 4);
    if (text == newValue.text) return newValue;
    // as long as before (all but a few letters): the cursor stays where it was
    return text.length == newValue.text.length
        ? newValue.copyWith(text: text)
        : TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
  }
}
