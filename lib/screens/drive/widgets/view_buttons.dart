import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/map/map_viewport.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// Under the small view: swap the two views; the map follows the robot or shows the route,
/// and the compass turns it north up or with the robot's heading.
class ViewButtons extends StatelessWidget {
  const ViewButtons({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final follow = c.viewport.mode == MapMode.follow;
    final fit = c.viewport.mode == MapMode.fit;
    final headingUp = c.viewport.headingUp;
    final pose = client.state.pose;
    // not localized: the map shows the robot looking up, unturned
    final rotation = pose == null ? 0.0 : c.viewport.rotationFor(pose.yaw);
    final turned = headingUp || c.viewport.rotation.abs() > 0.01;
    Widget button(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool on = false,
      double angle = 0,
    }) => Expanded(
      child: Tooltip(
        message: label,
        child: Material(
          color: on ? Palette.auto.withValues(alpha: 0.28) : glassColor(s.settings.panelOpacity),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Shape.control),
            side: BorderSide(color: on ? Palette.auto : Palette.tint.withAlpha(0x1A)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Shape.control),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(
              height: 34,
              child: Transform.rotate(
                angle: angle,
                child: Icon(icon, size: 18, color: on ? Palette.auto : Palette.text),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        button(Icons.swap_horiz_rounded, s.t('swap_views'), c.swapViews),
        const SizedBox(width: 5),
        button(Icons.gps_fixed_rounded, s.t('map_follow'), c.viewport.follow, on: follow),
        const SizedBox(width: 5),
        button(Icons.zoom_out_map_rounded, s.t('map_fit'), c.viewport.fit, on: fit),
        const SizedBox(width: 5),
        // the needle points to map north; turned or heading up: back to north up
        button(
          Icons.navigation_rounded,
          s.t(turned ? 'map_north' : 'map_heading'),
          turned ? c.viewport.northUp : c.viewport.trackHeading,
          on: headingUp,
          angle: -rotation,
        ),
      ],
    );
  }
}
