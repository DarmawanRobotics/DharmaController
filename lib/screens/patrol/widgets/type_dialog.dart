import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';

/// What the type dialog gives back: the type as edited, or that it is to be deleted.
class TypeEdit {
  const TypeEdit({this.name = '', this.desc = '', this.report = true, this.delete = false});

  final String name;

  /// Empty: keep the description the type has (a built-in one included).
  final String desc;
  final bool report;
  final bool delete;
}

/// Adds a finding type (name, description, reported) or changes or deletes one.
class TypeDialog extends StatefulWidget {
  const TypeDialog({
    super.key,
    required this.type,
    required this.taken,
    required this.canDelete,
    required this.t,
    required this.language,
  });

  /// Null for a new type.
  final InspectionCategory? type;

  /// Names already in use.
  final Set<String> taken;
  final bool canDelete;
  final String Function(String key, [Map<String, Object> args]) t;
  final String language;

  @override
  State<TypeDialog> createState() => _TypeDialogState();
}

class _TypeDialogState extends State<TypeDialog> {
  late final _name = TextEditingController(text: widget.type?.name ?? '');
  late final _desc = TextEditingController(
    text: widget.type != null && (widget.type!.ownDesc || !widget.type!.builtin)
        ? widget.type!.desc
        : '',
  );
  late bool _report = widget.type?.report ?? true;
  String? _nameError;
  String? _descError;

  String t(String key) => widget.t(key);

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _save() {
    final type = widget.type;
    final name = type?.name ?? findingTypeName(_name.text);
    final desc = _desc.text.trim().split(RegExp(r'\s+')).join(' ');
    setState(() {
      _nameError = name == null
          ? t('type_name_error')
          : (type == null && widget.taken.contains(name) ? t('type_name_taken') : null);
      _descError = desc.isEmpty && type == null && !builtinFindingTypes.contains(name)
          ? t('type_desc_required')
          : null;
    });
    if (_nameError != null || _descError != null) return;
    Navigator.pop(context, TypeEdit(name: name!, desc: desc, report: _report));
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    return AlertDialog(
      backgroundColor: Palette.panel,
      title: Text(type == null ? t('type_add') : t('type_edit'), style: Txt.title),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (type == null)
                TextField(
                  key: const ValueKey('type-name'),
                  controller: _name,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: t('type_name'),
                    hintText: 'unattended_bag',
                    errorText: _nameError,
                  ),
                )
              else
                Text(categoryLabel(widget.language, type.name), style: Txt.body),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('type-desc'),
                controller: _desc,
                maxLength: 200,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: t('type_desc'),
                  hintText: type != null && type.builtin ? type.desc : t('type_desc_hint'),
                  hintMaxLines: 3,
                  errorText: _descError,
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const ValueKey('type-report'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('type_report'), style: Txt.body),
                  value: _report,
                  onChanged: (report) => setState(() => _report = report),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.canDelete)
          TextButton(
            key: const ValueKey('type-delete'),
            onPressed: () => Navigator.pop(context, const TypeEdit(delete: true)),
            child: Text(t('type_delete'), style: TextStyle(color: Palette.stop)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel'))),
        FilledButton(key: const ValueKey('type-save'), onPressed: _save, child: Text(t('save'))),
      ],
    );
  }
}
