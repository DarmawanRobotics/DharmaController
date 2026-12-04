import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import 'model_tile.dart';

/// The models the robot can inspect with; tap one to switch to it.
class ModelList extends StatelessWidget {
  const ModelList({
    super.key,
    required this.models,
    required this.error,
    required this.status,
    required this.live,
    required this.switchingTo,
    required this.language,
    required this.onPick,
  });

  /// Null while they are being asked for.
  final List<InspectionModel>? models;
  final String? error;
  final InspectionStatus? status;

  /// The robot takes changes now.
  final bool live;

  /// The model being switched to, if any.
  final String? switchingTo;
  final String language;
  final ValueChanged<String> onPick;

  String t(String key, [Map<String, Object> args = const {}]) => tr(language, key, args);

  @override
  Widget build(BuildContext context) {
    final models = this.models;
    final error = this.error;
    final status = this.status;
    if (models == null) {
      return Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(color: Palette.auto)),
      );
    }
    if (error != null) return Text(error, style: Txt.body.copyWith(color: Palette.stop));
    if (models.isEmpty) return Text(t('no_models'), style: Txt.small);
    final current = status == null ? '' : fullModelName(status.model);
    final loading = status?.state == 'loading';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final model in models)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ModelTile(
              name: model.name,
              note: fullModelName(model.name) == current
                  ? t('model_active')
                  : switch (model.installed) {
                      true => t('model_ready'),
                      false => t('model_missing', {'name': model.name}),
                      null => t('model_unknown'),
                    },
              active: fullModelName(model.name) == current,
              working:
                  switchingTo == model.name || (loading && fullModelName(model.name) == current),
              onTap:
                  live &&
                      switchingTo == null &&
                      model.installed != false &&
                      fullModelName(model.name) != current
                  ? () => onPick(model.name)
                  : null,
            ),
          ),
      ],
    );
  }
}
