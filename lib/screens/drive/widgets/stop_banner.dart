import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';
import 'hold_button.dart';

/// STOP was pressed and the robot has not confirmed it ([TeleopClient.unconfirmedStop]): says to
/// use the robot's hardware stop, with the robot's words when it refused the stop.
///
/// While the link is live and the state shows no e-stop it carries the button to hold to
/// release: after an unconfirmed STOP the robot forwards only zero for this session until the
/// operator releases, and a release answered ok ends the banner.
class StopBanner extends StatelessWidget {
  const StopBanner({super.key, required this.c, required this.press});

  final DriveController c;
  final StopPress press;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final release = client.isLive && !client.state.estop;
    return Container(
      padding: EdgeInsets.fromLTRB(14, 6, release ? 6 : 14, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Shape.panel),
        gradient: const LinearGradient(colors: [Color(0xF2D7262B), Color(0xF2FF4D4F)]),
        boxShadow: [BoxShadow(color: Palette.stop.withValues(alpha: 0.45), blurRadius: 18)],
      ),
      child: Row(
        children: [
          const Icon(Icons.report_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.t('estop_unconfirmed'),
                  style: Txt.label.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  maxLines: 2,
                ),
                // e.g. "e-stop not confirmed by control/status"
                if (press.refusal.isNotEmpty)
                  Text(
                    press.refusal,
                    style: Txt.micro.copyWith(color: Colors.white),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (release) ...[
            const SizedBox(width: 8),
            HoldButton(
              label: s.t('estop_release'),
              busy: c.busy.contains('estop_release'),
              onHeld: () => c.run('estop_release', label: s.t('estop_released')),
            ),
          ],
        ],
      ),
    );
  }
}
