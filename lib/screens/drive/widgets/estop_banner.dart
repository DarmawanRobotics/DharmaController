import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';
import 'hold_button.dart';

/// The emergency stop is on: says so, with the button to hold to release it.
class EstopBanner extends StatelessWidget {
  const EstopBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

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
          const Icon(Icons.pan_tool_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.t('estop_on'),
              style: Txt.label.copyWith(color: Colors.white),
              maxLines: 2,
            ),
          ),
          const SizedBox(width: 8),
          HoldButton(
            label: s.t('estop_release'),
            busy: c.busy.contains('estop_release'),
            onHeld: () => c.run('estop_release', label: s.t('estop_released')),
          ),
        ],
      ),
    );
  }
}
