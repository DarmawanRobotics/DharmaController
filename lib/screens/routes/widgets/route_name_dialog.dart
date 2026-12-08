import 'package:material_ui/material_ui.dart';

import 'site_name_dialog.dart';

/// Asks for a route's new name as the robot keeps it: 1-48 of a-z, 0-9, `_` and `-`, a letter or
/// a digit first (the robot adds `.csv`). What is typed turns lowercase, its spaces into `_`, and a
/// `.csv` at its end goes; the rule shows under the field. Gives the name back, or null when
/// cancelled.
class RouteNameDialog extends StatelessWidget {
  const RouteNameDialog({super.key, required this.name, required this.t});

  /// The route's name now (its file without the folder and `.csv`), or empty to start blank.
  final String name;
  final String Function(String key) t;

  /// The longest name the robot takes.
  static const maxLength = NameDialog.maxLength;

  static final _rule = RegExp(r'^[a-z0-9][a-z0-9_-]{0,47}$');

  /// [text] as a name the robot takes (a trailing `.csv` dropped), or null when it breaks the rule.
  static String? valid(String text) {
    final name = text.endsWith('.csv') ? text.substring(0, text.length - 4) : text;
    return _rule.hasMatch(name) ? name : null;
  }

  @override
  Widget build(BuildContext context) => NameDialog(
    title: t('route_rename_title'),
    name: name,
    hint: t('route_name_hint'),
    valid: valid,
    invalid: t('route_name_rule'),
    helper: t('route_name_rule'),
    action: t('save'),
    cancel: t('cancel'),
    dropCsv: true,
    fieldKey: const ValueKey('route-name'),
    saveKey: const ValueKey('route-name-save'),
  );
}
