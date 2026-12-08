import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// Asks for a route's new name as the robot keeps it: 1-48 of a-z, 0-9, `_` and `-`, a letter or
/// a digit first (the robot adds `.csv`). What is typed turns lowercase, its spaces into `_`, and a
/// `.csv` at its end goes; the rule shows under the field. Gives the name back, or null when
/// cancelled.
class RouteNameDialog extends StatefulWidget {
  const RouteNameDialog({super.key, required this.name, required this.t});

  /// The route's name now (its file without the folder and `.csv`), or empty to start blank.
  final String name;
  final String Function(String key) t;

  /// The longest name the robot takes.
  static const maxLength = 48;

  static final _rule = RegExp(r'^[a-z0-9][a-z0-9_-]{0,47}$');

  /// [text] as a name the robot takes (a trailing `.csv` dropped), or null when it breaks the rule.
  static String? valid(String text) {
    final name = text.endsWith('.csv') ? text.substring(0, text.length - 4) : text;
    return _rule.hasMatch(name) ? name : null;
  }

  @override
  State<RouteNameDialog> createState() => _RouteNameDialogState();
}

class _RouteNameDialogState extends State<RouteNameDialog> {
  late final _text = TextEditingController(text: widget.name);

  /// The name to save: valid, and not the one it has.
  String? get _name {
    final name = RouteNameDialog.valid(_text.text);
    return name == null || name == widget.name ? null : name;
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
    final t = widget.t;
    final broken = _text.text.isNotEmpty && RouteNameDialog.valid(_text.text) == null;
    return AlertDialog(
      backgroundColor: Palette.panel,
      title: Text(t('route_rename_title'), style: Txt.title),
      content: SizedBox(
        width: 380,
        child: TextField(
          key: const ValueKey('route-name'),
          controller: _text,
          autofocus: true,
          maxLength: RouteNameDialog.maxLength,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          inputFormatters: [_RouteNameFormatter()],
          decoration: InputDecoration(
            hintText: t('route_name_hint'),
            helperText: broken ? null : t('route_name_rule'),
            errorText: broken ? t('route_name_rule') : null,
            // the whole rule: why a name is refused is at its end
            helperMaxLines: 2,
            errorMaxLines: 2,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('cancel'))),
        FilledButton(
          key: const ValueKey('route-name-save'),
          onPressed: _name == null ? null : _save,
          child: Text(t('save')),
        ),
      ],
    );
  }
}

/// Lowercase, a space becomes `_` and a `.csv` at the end goes (the robot adds it, and a pasted
/// file name then fits the 48 letters): a route's name as the robot keeps it.
class _RouteNameFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var text = newValue.text.toLowerCase().replaceAll(' ', '_');
    if (text.endsWith('.csv')) text = text.substring(0, text.length - 4);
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
