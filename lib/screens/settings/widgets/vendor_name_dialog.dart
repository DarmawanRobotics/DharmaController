import 'package:material_ui/material_ui.dart';

import '../../../app/branding.dart';
import '../../../theme/theme.dart';

/// Asks for the vendor's name; gives it back as it is kept (trimmed, empty for Dharma's), or
/// null when cancelled. Under the field the app's name as it would read.
class VendorNameDialog extends StatefulWidget {
  const VendorNameDialog({super.key, required this.name, required this.t});

  /// The vendor's own name now; empty while the app wears Dharma's.
  final String name;
  final String Function(String key, [Map<String, Object> args]) t;

  @override
  State<VendorNameDialog> createState() => _VendorNameDialogState();
}

class _VendorNameDialogState extends State<VendorNameDialog> {
  late final _text = TextEditingController(text: widget.name);

  String get _name => Brand.cleanName(_text.text);

  /// A name to save: another than the one kept.
  bool get _valid => _name != widget.name;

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
    final brand = Brand(vendor: _name.isEmpty ? Brand.defaultVendor : _name);
    return AlertDialog(
      backgroundColor: Palette.panel,
      title: Text(t('vendor_name_title'), style: Txt.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('vendor-name'),
              controller: _text,
              autofocus: true,
              maxLength: Brand.maxName,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: Brand.defaultVendor,
                helperText: t('vendor_name_hint', {'name': Brand.defaultVendor}),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.badge_rounded, size: 16, color: Palette.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${brand.headerWord}  ·  ${brand.appName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.label.copyWith(color: Palette.muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('cancel'))),
        FilledButton(
          key: const ValueKey('vendor-name-save'),
          onPressed: _valid ? _save : null,
          child: Text(t('save')),
        ),
      ],
    );
  }
}
