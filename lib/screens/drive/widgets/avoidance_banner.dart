import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';

/// Obstacle avoidance is off in REMOTE: says so in red, with the button to turn it on again.
class AvoidanceBanner extends StatelessWidget {
  const AvoidanceBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Shape.panel),
        gradient: const LinearGradient(colors: [Color(0xF2D7262B), Color(0xF2FF4D4F)]),
        boxShadow: [BoxShadow(color: Palette.stop.withValues(alpha: 0.45), blurRadius: 18)],
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.t('avoid_off_banner'),
              style: Txt.label.copyWith(color: Colors.white),
              maxLines: 2,
            ),
          ),
          if (c.client.welcome?.has('remote_avoidance') ?? false) ...[
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFFD7262B),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: c.busy.contains('remote_avoidance') ? null : () => c.setAvoidance(true),
              child: Text(s.t('avoid_on')),
            ),
          ],
        ],
      ),
    );
  }
}
