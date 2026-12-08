import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';

/// The finding types the inspection knows: report each or only watch it, tap one to change it,
/// add one. Each row, and adding, a glove high.
class TypeList extends StatelessWidget {
  const TypeList({
    super.key,
    required this.supported,
    required this.types,
    required this.error,
    required this.editable,
    required this.language,
    required this.onSave,
    required this.onEdit,
    this.maxTypes = 12,
  });

  /// The robot can list and take finding types.
  final bool supported;

  /// Null while they are being asked for.
  final List<InspectionCategory>? types;
  final String? error;

  /// The robot takes changes now.
  final bool editable;
  final String language;

  /// Sends the whole list with one type changed.
  final ValueChanged<List<InspectionCategory>> onSave;

  /// Opens the dialog for a type, or for a new one (null).
  final ValueChanged<InspectionCategory?> onEdit;
  final int maxTypes;

  String t(String key) => tr(language, key);

  @override
  Widget build(BuildContext context) {
    if (!supported) return Text(t('types_unsupported'), style: Txt.small);
    final types = this.types;
    final error = this.error;
    if (types == null) {
      return Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(color: Palette.auto)),
      );
    }
    if (error != null) return Text(error, style: Txt.body.copyWith(color: Palette.stop));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // its own Material: list tiles paint their ink there
        Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final type in types)
                ListTile(
                  key: ValueKey('type-${type.name}'),
                  dense: true,
                  // with its description a glove high (a tile with a subtitle does not keep
                  // minTileHeight)
                  minVerticalPadding: Gap.m,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    type.report ? Icons.campaign_rounded : Icons.visibility_rounded,
                    color: type.report ? Palette.stop : Palette.muted,
                  ),
                  title: Text(categoryLabel(language, type.name), style: Txt.body),
                  subtitle: Text(
                    type.desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.small,
                  ),
                  trailing: Switch(
                    value: type.report,
                    onChanged: editable
                        ? (report) => onSave([
                            for (final other in types)
                              other.name == type.name ? other.copyWith(report: report) : other,
                          ])
                        : null,
                  ),
                  onTap: editable ? () => onEdit(type) : null,
                ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('type-add'),
            style: TextButton.styleFrom(minimumSize: const Size(64, Hit.glove)),
            onPressed: editable && types.length < maxTypes ? () => onEdit(null) : null,
            icon: const Icon(Icons.add_rounded),
            label: Text(t('type_add')),
          ),
        ),
        Text(t('types_hint'), style: Txt.small),
      ],
    );
  }
}
