import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// Before another site is used: what a switch does, and whether the robot was switched on at the
/// site's start point (where the frame of a site mapped from the boot pose begins). True: yes,
/// localize it there; false: no or not sure; null: cancelled.
class OriginDialog extends StatelessWidget {
  const OriginDialog({super.key, required this.site, required this.t});

  final String site;
  final String Function(String key, [Map<String, Object> args]) t;

  @override
  Widget build(BuildContext context) {
    Widget choice(String key, String label, bool? answer, {bool primary = false}) {
      final style = ButtonStyle(
        minimumSize: WidgetStateProperty.all(const Size.fromHeight(Hit.glove)),
      );
      void pick() => Navigator.of(context).pop(answer);
      final child = Text(label, textAlign: TextAlign.center);
      return primary
          ? FilledButton(key: ValueKey(key), style: style, onPressed: pick, child: child)
          : OutlinedButton(key: ValueKey(key), style: style, onPressed: pick, child: child);
    }

    return AlertDialog(
      backgroundColor: Palette.panel,
      scrollable: true,
      title: Text(t('site_switch_title', {'site': site}), style: Txt.title.copyWith(fontSize: 20)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('site_switch_body', {'site': site}), style: Txt.body.copyWith(fontSize: 15)),
            const SizedBox(height: 14),
            Text(
              t('site_origin_question', {'site': site}),
              style: Txt.body.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            choice('origin-yes', t('site_origin_yes'), true, primary: true),
            const SizedBox(height: 8),
            choice('origin-no', t('site_origin_no'), false),
            const SizedBox(height: 8),
            choice('origin-cancel', t('cancel'), null),
          ],
        ),
      ),
    );
  }
}
