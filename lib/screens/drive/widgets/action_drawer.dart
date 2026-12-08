import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../robots/robot_actions.dart';
import '../../../theme/theme.dart';
import '../../../widgets/tile.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// Every action of the robot but its gaits (they have their own menu), in its groups (posture,
/// system, ...), three to a row; then Dharma's charging (Dock, Undock, Cancel) when the robot
/// offers it, and the advanced part, folded: the robot's own raw commands (its own dock and
/// undock). While the robot's own charging program has the robot, what moves it is off.
class ActionDrawer extends StatelessWidget {
  const ActionDrawer({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final all = c.offer.moreActions;
    final groups = all.where((group) => group.$1 != 'advanced').toList();
    final advanced = [
      for (final (id, actions) in all)
        if (id == 'advanced') ...actions,
    ];
    final basic = c.offer.basicActions;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    final dockingNow = client.state.docking;
    // three to a row, filling the drawer
    Widget tiles(List<Widget> Function(double width) build) => LayoutBuilder(
      builder: (context, box) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: build(((box.maxWidth - 2 * 6) / 3).floorToDouble()),
      ),
    );
    Widget grid(List<RobotAction> actions) => tiles(
      (width) => [
        for (final action in actions)
          Tile(
            icon: action.icon,
            glyph: action.gait?.glyph,
            label: action.label(language),
            width: width,
            height: 54,
            busy: c.busy.contains(action.name),
            onPressed: connected && !c.waits(action)
                ? () {
                    c.closeActions();
                    c.runAction(action);
                  }
                : null,
          ),
      ],
    );
    // Dharma's charging from the site's charging point, each command asked first
    Widget docking() => tiles(
      (width) => [
        for (final (command, icon) in const [
          ('dock_start', Icons.ev_station_rounded),
          ('dock_stop', Icons.logout_rounded),
          ('dock_cancel', Icons.cancel_rounded),
        ])
          Tile(
            key: ValueKey('drawer-$command'),
            icon: icon,
            label: s.t(command),
            width: width,
            height: 54,
            tint: command == 'dock_cancel' ? Palette.stop : null,
            busy: c.busy.contains(command),
            // to the dock only from idle or after a failure, not while docking already runs
            onPressed:
                connected &&
                    client.welcome!.has(command) &&
                    (command != 'dock_start' ||
                        dockingNow == null ||
                        dockingNow.idle ||
                        dockingNow.state == 'failed')
                ? () {
                    c.closeActions();
                    c.dock(command);
                  }
                : null,
          ),
      ],
    );
    return Container(
      decoration: glassBox(s.settings.panelOpacity)
          .copyWith(color: Palette.veil.withValues(alpha: math.max(0.85, s.settings.panelOpacity))),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.t('actions_title'), style: Txt.title.copyWith(fontSize: 16)),
                ),
                IconButton(
                  onPressed: c.closeActions,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
              children: [
                if (basic.isNotEmpty) ...[_groupTitle(s.t('group_basic')), grid(basic)],
                for (final (id, actions) in groups) ...[
                  _groupTitle(_groupLabel(id)),
                  grid(actions),
                ],
                if (c.offersDocking) ...[_groupTitle(s.t('group_charge')), docking()],
                if (advanced.isNotEmpty) ...[
                  InkWell(
                    key: const ValueKey('drawer-advanced'),
                    borderRadius: BorderRadius.circular(Shape.control),
                    onTap: c.toggleAdvanced,
                    child: Row(
                      children: [
                        Expanded(child: _groupTitle(s.t('group_advanced'))),
                        Padding(
                          padding: const EdgeInsets.only(top: 2, right: 4),
                          child: Icon(
                            c.advancedOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            size: 18,
                            color: Palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.advancedOpen) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                      child: Text(s.t('advanced_hint'), style: Txt.small),
                    ),
                    grid(advanced),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 0, 6),
    child: Text(text.toUpperCase(), style: Txt.micro),
  );

  String _groupLabel(String id) {
    final label = s.t('group_$id');
    return label == 'group_$id' ? id.replaceAll('_', ' ') : label;
  }
}
