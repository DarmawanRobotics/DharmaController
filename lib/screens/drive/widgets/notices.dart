import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/segments.dart';
import '../../../widgets/toast.dart';
import '../drive_controller.dart';
import 'avoidance_banner.dart';
import 'dock_patrol_banner.dart';
import 'docking_banner.dart';
import 'estop_banner.dart';
import 'field_banner.dart';
import 'link_overlay.dart';
import 'mode_switch.dart';
import 'status_pill.dart';
import 'stop_banner.dart';

/// The camera choice (when the camera is the big view), the recording or patrol state, path
/// shift beside the route, a patrol from the dock (its phase while it runs, for a while how it
/// ended), the docking, the e-stop or a STOP the robot has not confirmed (one banner at a time),
/// obstacle avoidance off, what the protective field does (on a robot that sends its field view),
/// why the robot does not move as asked, a missing controller and the last message.
class Notices extends StatelessWidget {
  const Notices({super.key, required this.c, required this.mapMain, this.pathShift});

  final DriveController c;

  /// The map is the big view (else the camera).
  final bool mapMain;

  /// Path shift's chip (PathShiftChip.slot), built by the drive screen when path shift changes:
  /// the same widget through the notices' every build, so a state of the robot does not build it.
  final Widget? pathShift;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final status = StatusPill.of(c);
    final holdBack = ModeSwitch.holdBack(client.state);
    final field = s.settings.showWarnings ? FieldBanner.of(c) : null;
    final cameras = c.offer.cameras;
    final camera = c.offer.camera;
    final language = s.settings.language;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!mapMain && cameras.length > 1 && camera != null)
          Padding(
            key: const ValueKey('cameras'),
            padding: const EdgeInsets.only(bottom: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Segments<String>(
                height: 32,
                fontSize: cameras.length > 5 ? 10 : 11,
                padding: cameras.length > 5 ? 7 : 10,
                minWidth: cameras.length > 5 ? 34 : 44,
                segments: [
                  for (final c in cameras)
                    Segment(
                      c.id,
                      c.label(language),
                      color: Palette.text,
                      icon: c.panorama
                          ? Icons.panorama_horizontal_rounded
                          : (c.thermal ? Icons.local_fire_department_rounded : null),
                    ),
                ],
                selected: camera.id,
                onSelect: c.pickCamera,
              ),
            ),
          ),
        if (s.settings.showWarnings && !s.sticks.any(s.settings))
          IgnorePointer(
            key: const ValueKey('no-gamepad'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToastView(
                toast: Toast(
                  s.t(s.settings.controller == Controller.g12 ? 'no_h12' : 'no_gamepad'),
                  color: Palette.caution,
                  icon: Icons.videogame_asset_off_rounded,
                ),
              ),
            ),
          ),
        if (status != null)
          IgnorePointer(
            key: const ValueKey('status'),
            child: Padding(padding: const EdgeInsets.only(bottom: 8), child: status),
          ),
        // path shift passing an obstacle: how far beside the route, under what the route does;
        // keyed, so a pill coming or going does not build it anew
        if (pathShift case final shift?)
          KeyedSubtree(key: const ValueKey('path-shift-slot'), child: shift),
        // a patrol from the dock: its phase from the state while it runs (also while the link is
        // lost), then for a while how it ended
        if (c.dockPatrol case final patrol?)
          Padding(
            key: const ValueKey('dock-patrol'),
            padding: const EdgeInsets.only(bottom: 8),
            child: DockPatrolBanner(c: c, patrol: patrol),
          )
        else if (c.dockPatrolEnd case final end?)
          Padding(
            key: const ValueKey('dock-patrol-end'),
            padding: const EdgeInsets.only(bottom: 8),
            child: DockPatrolEndBanner(c: c, end: end),
          ),
        // charging from the charging point: always, it says why the controls are locked
        if (!(client.state.docking?.idle ?? true))
          Padding(
            key: const ValueKey('docking'),
            padding: const EdgeInsets.only(bottom: 8),
            child: DockingBanner(c: c),
          ),
        // STOP pressed and not confirmed: always, as the e-stop banner, and instead of it. A state
        // with the e-stop from before the press does not confirm the press, and the two banners
        // would contradict each other; a state after the press confirms it, and the e-stop banner
        // takes over. Where the link overlay blurs the screen, the overlay shows it.
        if (client.unconfirmedStop case final press?) ...[
          if (!LinkOverlay.blurs(client.status))
            Padding(
              key: const ValueKey('stop-unconfirmed'),
              padding: const EdgeInsets.only(bottom: 8),
              child: StopBanner(c: c, press: press),
            ),
        ] else if (client.state.estop)
          Padding(
            key: const ValueKey('estop'),
            padding: const EdgeInsets.only(bottom: 8),
            child: EstopBanner(c: c),
          ),
        if (s.settings.showWarnings && c.avoidanceOff)
          Padding(
            key: const ValueKey('avoidance-off'),
            padding: const EdgeInsets.only(bottom: 8),
            child: AvoidanceBanner(c: c),
          ),
        // the side cameras degraded or down while switched on: one small amber chip
        if (c.sideCameraTrouble case final side?)
          IgnorePointer(
            key: const ValueKey('side-camera-chip'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToastView(
                toast: Toast(
                  s.t('side_camera_chip', {'state': s.t('side_camera_state_${side.state}')}),
                  color: Palette.caution,
                  icon: Icons.switch_video_rounded,
                ),
              ),
            ),
          ),
        // a map layer switched on in Settings that the robot says waits or is unavailable: one
        // quiet chip, never an error
        if (c.layerNote case final note?)
          IgnorePointer(
            key: const ValueKey('layer-note'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToastView(
                toast: Toast(note, color: Palette.muted, icon: Icons.hourglass_top_rounded),
              ),
            ),
          ),
        // what the protective field does, the map drawing why
        if (field != null)
          IgnorePointer(
            key: const ValueKey('field'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FieldBanner(c: c, why: field),
            ),
          ),
        // driving in REMOTE: why the robot does not move as asked (the status bar's field cell
        // says it too, also with the warnings off); the field's banner says it instead
        if (s.settings.showWarnings && client.state.remote && holdBack != null && field == null)
          IgnorePointer(
            key: const ValueKey('hold-back'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: HoldBackChip(s: s, why: holdBack, scale: client.state.speedScale),
            ),
          ),
        IgnorePointer(
          key: const ValueKey('toast'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            // in from above, out the same way
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            child: c.toast == null
                ? const SizedBox.shrink()
                : ToastView(key: ValueKey(c.toast), toast: c.toast!),
          ),
        ),
      ],
    );
  }
}
