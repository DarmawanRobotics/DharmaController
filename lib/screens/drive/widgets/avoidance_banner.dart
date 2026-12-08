import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';

/// Obstacle avoidance is off in REMOTE: a short red pill, with the button that turns it on again.
/// It keeps to its own width, so the picture stays in view.
class AvoidanceBanner extends StatelessWidget {
  const AvoidanceBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final offered = c.client.welcome?.has('remote_avoidance') ?? false;
    return Container(
      padding: EdgeInsets.fromLTRB(10, 4, offered ? 4 : 12, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Shape.control),
        gradient: const LinearGradient(colors: [Color(0xF2D7262B), Color(0xF2FF4D4F)]),
        boxShadow: [BoxShadow(color: Palette.stop.withValues(alpha: 0.35), blurRadius: 12)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_rounded, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              s.t('avoid_off_banner'),
              style: Txt.label.copyWith(color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (offered) ...[
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFFD7262B),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: c.busy.contains('remote_avoidance') ? null : () => c.setAvoidance(true),
              child: Text(s.t('avoid_on'), style: Txt.label.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
