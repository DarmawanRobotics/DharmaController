import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../widgets/status_banner.dart';
import '../drive_controller.dart';

/// Charging from the charging point while the docking is not idle: what it does, whether the
/// robot charges and the robot's own words, in a solid banner. While the robot's own program has
/// the robot it says that the robot cannot be moved, and that STOP aborts that program. The one
/// command that fits beside it: cancel on the way to the dock, undock on it.
class DockingBanner extends StatelessWidget {
  const DockingBanner({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final docking = c.client.state.docking;
    if (docking == null || docking.idle) return const SizedBox.shrink();
    bool has(String command) => c.client.welcome?.has(command) ?? false;
    final (tone, icon) = switch (docking.state) {
      'going' => (BannerTone.info, Icons.ev_station_rounded),
      'aligning' => (BannerTone.info, Icons.center_focus_strong_rounded),
      'program' => (BannerTone.caution, Icons.battery_charging_full_rounded),
      'docked' => (BannerTone.ok, Icons.power_rounded),
      'undocking' => (BannerTone.caution, Icons.logout_rounded),
      _ => (BannerTone.danger, Icons.error_rounded),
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
    return StatusBanner(
      key: ValueKey('docking-${docking.state}'),
      tone: tone,
      icon: icon,
      text: text,
      // the warning is whole on a small screen too
      detail: docking.locks ? s.t('docking_locked') : null,
      action: command == null
          ? null
          : BannerAction(
              s.t(command),
              c.busy.contains(command) ? null : () => c.dock(command),
              key: ValueKey('docking-$command'),
            ),
    );
  }
}
