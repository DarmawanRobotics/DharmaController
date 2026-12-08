import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// Asks for a route's new name; gives it back trimmed, or null when cancelled.
class RouteNameDialog extends StatefulWidget {
  const RouteNameDialog({super.key, required this.name, required this.t});

  /// The route's name now (empty when it has none of its own).
  final String name;
  final String Function(String key) t;

  /// The longest name the robot is asked to keep.
  static const maxLength = 40;

  @override
  State<RouteNameDialog> createState() => _RouteNameDialogState();
}

class _RouteNameDialogState extends State<RouteNameDialog> {
  late final _text = TextEditingController(text: widget.name);

  String get _name => _text.text.trim();

  /// A name to save: not empty, and not the one it has.
  bool get _valid => _name.isNotEmpty && _name != widget.name;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (_valid) Navigator.of(context).pop(_name);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return AlertDialog(
      backgroundColor: Palette.panel,
      title: Text(t('route_rename_title'), style: Txt.title),
      content: SizedBox(
        width: 360,
        child: TextField(
          key: const ValueKey('route-name'),
          controller: _text,
          autofocus: true,
          maxLength: RouteNameDialog.maxLength,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(hintText: t('route_name_hint')),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('cancel'))),
        FilledButton(
          key: const ValueKey('route-name-save'),
          onPressed: _valid ? _save : null,
          child: Text(t('save')),
        ),
      ],
    );
  }
}
