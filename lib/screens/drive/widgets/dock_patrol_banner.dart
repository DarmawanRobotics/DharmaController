import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../protocol/docking.dart';
import '../../../widgets/status_banner.dart';
import '../drive_controller.dart';

/// A patrol from the dock while it runs: its phase and what it waits for (the robot's words),
/// then that it is a patrol from the dock and its route. The bar's End ends it in every phase.
class DockPatrolBanner extends StatelessWidget {
  const DockPatrolBanner({super.key, required this.c, required this.patrol});

  final DriveController c;

  /// The patrol under way ([DockPatrol.running]).
  final DockPatrol patrol;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final icon = switch (patrol.phase) {
      'undocking' => Icons.logout_rounded,
      'starting' => Icons.hourglass_top_rounded,
      'patrolling' => Icons.route_rounded,
      'returning' => Icons.ev_station_rounded,
      _ => Icons.power_rounded,
    };
    return StatusBanner(
      key: ValueKey('dock-patrol-${patrol.phase}'),
      tone: BannerTone.info,
      icon: icon,
      text: [
        s.t('dock_patrol_${patrol.phase}'),
        if (patrol.message.isNotEmpty) patrol.message,
      ].join('  ·  '),
      detail: [s.t('dock_patrol'), if (patrol.route.isNotEmpty) patrol.route].join('  ·  '),
    );
  }
}

/// How a patrol from the dock ended, for a while after it did: on the dock, failed (with why) or
/// cancelled. After a failure or a cancel the robot stands where it was: "Kembali ke dock"
/// (`dock_start`), when the robot offers it.
class DockPatrolEndBanner extends StatelessWidget {
  const DockPatrolEndBanner({super.key, required this.c, required this.end});

  final DriveController c;

  /// The patrol that ended ([DockPatrol.ended]).
  final DockPatrol end;

  Services get s => c.s;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = switch (end.phase) {
      'docked' => (BannerTone.ok, Icons.power_rounded),
      'cancelled' => (BannerTone.caution, Icons.stop_circle_rounded),
      _ => (BannerTone.danger, Icons.error_rounded),
    };
    final why = end.phase == 'failed' && end.message.isNotEmpty ? end.message : null;
    final back = end.phase != 'docked' && c.offersDocking;
    return StatusBanner(
      key: ValueKey('dock-patrol-end-${end.phase}'),
      tone: tone,
      icon: icon,
      text: s.t('dock_patrol_end', {'how': s.t('dock_patrol_${end.phase}')}),
      // why it failed, else which route it ran
      detail: why ?? (end.route.isEmpty ? null : end.route),
      action: back
          ? BannerAction(
              s.t('dock_patrol_back'),
              c.busy.contains('dock_start') ? null : c.dockAgain,
              key: const ValueKey('dock-patrol-back'),
            )
          : null,
    );
  }
}
