import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// Charging from the charging point while the docking is not idle: what it does, whether the
/// robot charges and the robot's own words. While the robot's own program has the robot it says
/// that the robot cannot be moved, and that STOP aborts that program. The one command that fits
/// beside it:
/// cancel on the way to the dock, undock on it.
class DockingBanner extends StatelessWidget {
  const DockingBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final docking = c.client.state.docking;
    if (docking == null || docking.idle) return const SizedBox.shrink();
    bool has(String command) => c.client.welcome?.has(command) ?? false;
    final (color, icon) = switch (docking.state) {
      'going' => (Palette.auto, Icons.ev_station_rounded),
      'aligning' => (Palette.auto, Icons.center_focus_strong_rounded),
      'program' => (Palette.caution, Icons.battery_charging_full_rounded),
      'docked' => (Palette.ok, Icons.power_rounded),
      'undocking' => (Palette.caution, Icons.logout_rounded),
      _ => (Palette.stop, Icons.error_rounded),
    };
    final text = [
      s.t('docking_${docking.state}'),
      if (docking.charging == true) s.t('docking_charging'),
      if (docking.message.isNotEmpty) docking.message,
    ].join('  ·  ');
    final command = docking.approaching && has('dock_cancel')
        ? 'dock_cancel'
        : (docking.state == 'docked' || docking.state == 'program') && has('dock_stop')
        ? 'dock_stop'
        : null;
    return Glass(
      key: ValueKey('docking-${docking.state}'),
      color: Palette.veil.withAlpha(0xE6),
      border: color.withValues(alpha: 0.6),
      radius: Shape.control,
      padding: EdgeInsets.fromLTRB(12, 6, command == null ? 14 : 6, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: Txt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (docking.locks)
                  Text(
                    s.t('docking_locked'),
                    style: Txt.micro.copyWith(color: Palette.caution),
                    // the warning is whole on a small screen too
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (command != null) ...[
            const SizedBox(width: 10),
            TextButton(
              key: ValueKey('docking-$command'),
              style: TextButton.styleFrom(
                foregroundColor: command == 'dock_cancel' ? Palette.stop : Palette.text,
                backgroundColor: Palette.panel.withValues(alpha: 0.7),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: c.busy.contains(command) ? null : () => c.dock(command),
              child: Text(s.t(command), style: Txt.label.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
