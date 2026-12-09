import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/build_probe.dart';
import '../../../widgets/tile.dart';
import '../../patrol/inspection_look.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';
import '../mapping_tools.dart';
import 'mode_switch.dart';

/// AUTO / REMOTE on the left, the settings on the right, and in the middle only the tools that
/// apply now: recording a route (finish, stop point, PTZ pose, tags), a patrol under way (pause
/// or resume, end), mapping a site (save, finish, cancel), else record, tags, localize, routes
/// (or sites), "Mulai & akhiri di dock" when the robot offers a patrol from the dock, start; and
/// the inspection page. With sites the tags and, once the robot is localized, localizing are in
/// the active site's detail on the sites page, not here. A patrol from the dock under way has
/// End in every phase, and pause or resume only while its route runs.
class BottomBar extends StatelessWidget {
  const BottomBar({
    super.key,
    required this.c,
    required this.onOpenRoutes,
    required this.onOpenPatrol,
    required this.onOpenSettings,
  });

  final DriveController c;

  /// The pages the tools open.
  final VoidCallback onOpenRoutes;
  final VoidCallback onOpenPatrol;
  final VoidCallback onOpenSettings;

  Services get s => c.s;
  TeleopClient get client => c.client;

  /// The bar's height: a glove's.
  static const height = Hit.glove;

  /// Everything the bar shows of the robot, as plain values: the drive screen builds the bar
  /// again only when this changes, not for a state that only moved the robot.
  static Object? pick(DriveController c) {
    final client = c.client;
    final state = client.state;
    final look = inspectionLook(state.inspection);
    return (
      client.welcome,
      client.status == LinkStatus.connected && state.seq != 0,
      state.mode,
      state.field,
      state.localized,
      state.recording,
      state.nav,
      state.dockLocked,
      c.dockPatrol?.phase,
      c.fromDock,
      state.mapping?.site,
      look.color,
      look.icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    BuildProbe.hit('drive.bottom');
    final state = client.state;
    final welcome = client.welcome;
    bool has(String command) => welcome?.has(command) ?? false;
    bool busy(String command) => c.busy.contains(command);
    // with sites, the active site's detail has the tags and localizing
    final sites = has('list_sites');
    final recording = state.recording;
    final paused = state.navPaused;
    final patrolling = !DriveController.idleNav.contains(state.nav) || paused;
    // a patrol from the dock under way: ended from here in every phase, paused only while its
    // route runs; nothing starts meanwhile
    final dockPatrol = c.dockPatrol;
    final pauses = patrolling && (dockPatrol == null || dockPatrol.phase == 'patrolling');
    // a recording or a patrol keeps its own tools (the way to end it) while a site is mapped
    final mapping = has('mapping_stop') ? state.mapping : null;
    final inspection = inspectionLook(state.inspection);
    // the robot's own charging program has the robot: no start or resume of a patrol
    final locked = c.dockLocked;
    final starting = busy('nav_start') || busy('dock_patrol');
    Widget tool(
      IconData icon,
      String label,
      VoidCallback? onPressed, {
      Color? tint,
      bool active = false,
      bool isBusy = false,
      String? tooltip,
      bool? toggled,
      Key? key,
    }) => Tile(
      key: key,
      icon: icon,
      label: label,
      onPressed: onPressed,
      tint: tint,
      active: active,
      busy: isBusy,
      width: Hit.glove,
      height: Hit.min,
      framed: false,
      tooltip: tooltip,
      toggled: toggled,
    );

    final tools = <Widget>[
      // obstacle avoidance in REMOTE: on, or off after a confirmation (a red banner says so)
      if (state.remote && has('remote_avoidance'))
        tool(
          c.avoidanceOff ? Icons.shield_outlined : Icons.shield_rounded,
          s.t(c.avoidanceOff ? 'act_avoid_off' : 'act_avoid_on'),
          () => c.setAvoidance(c.avoidanceOff),
          tint: c.avoidanceOff ? Palette.stop : Palette.ok,
          active: c.avoidanceOff,
          isBusy: busy('remote_avoidance'),
        ),
      if (recording) ...[
        if (has('record_stop'))
          tool(
            Icons.stop_circle_rounded,
            s.t('act_finish'),
            c.toggleRecording,
            tint: Palette.stop,
            active: true,
            isBusy: busy('record_stop'),
          ),
        if (has('mark_stop'))
          tool(
            Icons.add_location_alt_rounded,
            s.t('act_stop_point'),
            c.markStop,
            tint: Palette.caution,
            isBusy: busy('mark_stop'),
          ),
        if (c.offer.profile.hasPtz && has('ptz_add_pose'))
          tool(
            Icons.add_a_photo_rounded,
            s.t('act_ptz_pose'),
            c.addPtzPose,
            tint: Palette.auto,
            isBusy: busy('ptz_add_pose'),
          ),
        if (has('record_tags'))
          tool(
            Icons.qr_code_2_rounded,
            s.t('act_tags'),
            () => c.run('record_tags', label: s.t('tags_recorded')),
            isBusy: busy('record_tags'),
          ),
      ] else if (patrolling || dockPatrol != null) ...[
        if (pauses && has('nav_pause'))
          tool(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            s.t(paused ? 'act_resume' : 'act_pause'),
            paused && locked ? null : c.navPrimary,
            tint: Palette.auto,
            active: !paused,
            isBusy: busy('nav_pause') || busy('nav_resume'),
          ),
        // a patrol from the dock ends the same way, in every phase (the robot stays where it is)
        if (has('nav_stop'))
          tool(
            Icons.stop_rounded,
            s.t('act_end'),
            () => c.run('nav_stop', label: s.t('nav_ended')),
            isBusy: busy('nav_stop'),
            key: const ValueKey('bar-end'),
          ),
      ] else if (mapping != null) ...[
        if (has('mapping_save'))
          tool(
            Icons.save_rounded,
            s.t('act_map_save'),
            c.mappingBusy ? null : () => c.saveMap(mapping.site),
            tint: Palette.auto,
            isBusy: busy(MappingTools.saving),
            key: const ValueKey('mapping-save'),
          ),
        tool(
          Icons.check_circle_rounded,
          s.t('act_map_finish'),
          c.mappingBusy ? null : () => c.finishMap(mapping.site),
          tint: Palette.ok,
          isBusy: busy(MappingTools.finishing),
          key: const ValueKey('mapping-finish'),
        ),
        tool(
          Icons.close_rounded,
          s.t('act_map_cancel'),
          c.mappingBusy ? null : () => c.cancelMap(mapping.site),
          tint: Palette.stop,
          isBusy: busy(MappingTools.cancelling),
          key: const ValueKey('mapping-cancel'),
        ),
      ] else ...[
        if (has('record_start'))
          tool(
            Icons.fiber_manual_record_rounded,
            s.t('act_record'),
            c.toggleRecording,
            tint: Palette.stop,
            isBusy: busy('record_start'),
          ),
        if (has('record_tags') && !sites)
          tool(
            Icons.qr_code_2_rounded,
            s.t('act_tags'),
            () => c.run('record_tags', label: s.t('tags_recorded')),
            isBusy: busy('record_tags'),
          ),
        // not localized: here as well, at hand
        if (has('localize') && (!sites || !state.localized))
          tool(
            Icons.my_location_rounded,
            s.t('act_localize'),
            () => c.run('localize', label: s.t('localized')),
            isBusy: busy('localize'),
            key: const ValueKey('bar-localize'),
          ),
        // with sites the page is "Sites & routes"
        if (sites)
          tool(Icons.location_city_rounded, s.t('act_sites'), onOpenRoutes)
        else if (has('list_routes') && has('load_route'))
          tool(Icons.route_rounded, s.t('act_routes'), onOpenRoutes),
        if (has('nav_start')) ...[
          // "Mulai & akhiri di dock": lit when Start runs a patrol from the dock
          if (c.offersDockPatrol)
            tool(
              Icons.ev_station_rounded,
              s.t('dock_patrol_toggle'),
              starting ? null : c.toggleFromDock,
              tint: c.fromDock ? Palette.auto : null,
              active: c.fromDock,
              tooltip: s.t('dock_patrol_toggle_full'),
              toggled: c.fromDock,
              key: const ValueKey('bar-from-dock'),
            ),
          tool(
            Icons.play_arrow_rounded,
            s.t('act_start'),
            locked ? null : c.navPrimary,
            tint: Palette.auto,
            isBusy: starting,
            key: const ValueKey('bar-start'),
          ),
        ],
      ],
      if (!recording && (has('inspection_set') || has('people_set') || has('nav_speed')))
        tool(inspection.icon, s.t('act_inspection'), onOpenPatrol, tint: inspection.color),
    ];

    const dividerWidth = 1 + 2 * 6.0;
    Widget divider() => Container(
      width: 1,
      height: 32,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: Palette.line,
    );
    return Center(
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: glassBox(s.settings.panelOpacity),
        // AUTO / REMOTE and the settings stay put; only the tools between them scroll. A bar
        // too short for the switch and the settings (beside the touch sticks, large text) shrinks
        // the switch to fit rather than run off its end.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room =
                constraints.maxWidth - Hit.glove - dividerWidth * (tools.isNotEmpty ? 2 : 1);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: room < 0 ? 0 : room),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ModeSwitch(c: c),
                  ),
                ),
                divider(),
                Flexible(
                  child: SingleChildScrollView(
                    key: const ValueKey('bar-tools'),
                    scrollDirection: Axis.horizontal,
                    child: Row(mainAxisSize: MainAxisSize.min, children: tools),
                  ),
                ),
                if (tools.isNotEmpty) divider(),
                tool(Icons.settings_rounded, s.t('act_settings'), onOpenSettings),
              ],
            );
          },
        ),
      ),
    );
  }
}
