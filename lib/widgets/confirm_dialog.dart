import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Asks before an action: [title], [body], then [cancel] on the left and [action] on the right,
/// apart, both a glove's height. A [destructive] action is filled red. True when the action was
/// chosen; [actionKey] marks its button.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  required String cancel,
  bool destructive = false,
  Key? actionKey,
  IconData? icon,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Palette.panel,
      scrollable: true,
      icon: icon == null
          ? null
          : Icon(icon, color: destructive ? Palette.stop : Palette.auto, size: 30),
      title: Text(title, style: Txt.title.copyWith(fontSize: 20)),
      content: SizedBox(width: 460, child: Text(body, style: Txt.body.copyWith(fontSize: 15))),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(112, 56)),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(cancel),
            ),
            const Spacer(),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: FilledButton(
                key: actionKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(140, 56),
                  backgroundColor: destructive ? Palette.stop : null,
                  foregroundColor: destructive ? Colors.white : null,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(
                  action,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return ok ?? false;
}
