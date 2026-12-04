import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../app/version.dart';
import '../../../theme/theme.dart';

/// The bottom line of the start screen: the version (three taps open the admin settings) and
/// how the handheld was recognised.
class ConnectFooter extends StatelessWidget {
  const ConnectFooter({super.key, required this.services, required this.onVersionTap});

  final Services services;
  final VoidCallback onVersionTap;

  @override
  Widget build(BuildContext context) {
    final s = services;
    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onVersionTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(s.t('version', {'v': appVersion}), style: Txt.small),
          ),
        ),
        const Spacer(),
        Text(
          s.settings.chosenController == null ? s.t('controller_detected') : 'manual',
          style: Txt.small.copyWith(color: Palette.muted.withValues(alpha: 0.6)),
        ),
      ],
    );
  }
}
