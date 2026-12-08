import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../widgets/status_banner.dart';
import '../drive_controller.dart';

/// Obstacle avoidance is off in REMOTE: a short red banner, with the button that turns it on
/// again. It keeps to its own width, so the picture stays in view.
class AvoidanceBanner extends StatelessWidget {
  const AvoidanceBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final offered = c.client.welcome?.has('remote_avoidance') ?? false;
    return StatusBanner(
      tone: BannerTone.danger,
      icon: Icons.warning_rounded,
      text: s.t('avoid_off_banner'),
      action: offered
          ? BannerAction(
              s.t('avoid_on'),
              c.busy.contains('remote_avoidance') ? null : () => c.setAvoidance(true),
              key: const ValueKey('avoidance-on'),
            )
          : null,
    );
  }
}
