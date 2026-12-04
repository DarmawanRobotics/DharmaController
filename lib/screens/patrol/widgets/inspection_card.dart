import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../inspection_look.dart';

/// What the inspection is doing now: its state, its model, how much it looked at and reported,
/// its queue and what it saw last.
class InspectionCard extends StatelessWidget {
  const InspectionCard({super.key, required this.status, required this.language});

  /// Null while the robot says nothing about the inspection.
  final InspectionStatus? status;
  final String language;

  String t(String key, [Map<String, Object> args = const {}]) => tr(language, key, args);

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final look = inspectionLook(status);
    final lines = <String>[];
    if (status == null) {
      lines.add(t('inspection_missing'));
    } else {
      if (status.model.isNotEmpty) lines.add(status.model);
      lines.add(t('inspection_counts', {'n': status.count, 'm': status.reports}));
      if (status.queue > 0 || (status.pace == 'interval' && status.queueMax > 0)) {
        lines.add(t('queue_line', {'n': status.queue, 'm': status.queueMax}));
      }
      final last = status.last;
      if (last != null) lines.add(_lastText(last));
      if (status.state == 'error' && status.error.isNotEmpty) lines.add(status.error);
    }
    return Glass(
      color: Palette.panel,
      border: look.color.withValues(alpha: 0.5),
      radius: 14,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(look.icon, size: 18, color: look.color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t(look.key), style: Txt.title.copyWith(color: look.color)),
              ),
            ],
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(line, style: Txt.small.copyWith(color: Palette.text)),
            ),
        ],
      ),
    );
  }

  String _lastText(InspectionResult last) {
    final what = last.clear ? t('cat_none') : categoryLabel(language, last.category);
    final age = last.age;
    final parts = [
      t('last_result', {'what': what}),
      '${(last.latencyMs / 1000).toStringAsFixed(1)} s',
      if (age != null) age < 60 ? t('ago_s', {'n': age}) : t('ago_min', {'n': age ~/ 60}),
      if (last.waited > 1) t('waited', {'n': last.waited}),
      if (last.reported) t('reported'),
    ];
    final text = parts.join('  ·  ');
    return last.description.isEmpty ? text : '$text\n${last.description}';
  }
}
