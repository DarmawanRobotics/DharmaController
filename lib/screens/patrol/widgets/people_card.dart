import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';

/// Person detection: on or off, and how many people it sees.
class PeopleCard extends StatelessWidget {
  const PeopleCard({
    super.key,
    required this.people,
    required this.language,
    required this.onChanged,
  });

  /// Null while the robot says nothing about person detection.
  final PeopleStatus? people;
  final String language;

  /// Turns it on or off; null while the robot cannot be told.
  final ValueChanged<bool>? onChanged;

  String t(String key, [Map<String, Object> args = const {}]) => tr(language, key, args);

  @override
  Widget build(BuildContext context) {
    final people = this.people;
    final lines = <String>[];
    if (people == null) {
      lines.add(t('people_missing'));
    } else {
      final count = people.count;
      if (count != null) {
        lines.add(
          t('people_detail', {'n': count, 'ms': people.latencyMs, 'backend': people.backend}),
        );
      }
      if (people.state == 'error' && people.error.isNotEmpty) lines.add(people.error);
    }
    return Glass(
      color: Palette.panel,
      radius: 14,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('section_people'), style: Txt.title),
          // its own Material: the panel's colour would hide the tile's ink
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const ValueKey('people-switch'),
              dense: true,
              // with its hint a glove high (a tile with a subtitle does not keep minTileHeight)
              minVerticalPadding: Gap.m,
              contentPadding: EdgeInsets.zero,
              title: Text(t('people_switch'), style: Txt.body),
              subtitle: Text(t('people_switch_hint'), style: Txt.small),
              value: people?.on ?? false,
              onChanged: onChanged,
            ),
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(line, style: Txt.small.copyWith(color: Palette.text)),
            ),
        ],
      ),
    );
  }
}
