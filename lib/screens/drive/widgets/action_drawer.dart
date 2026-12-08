import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../robots/robot_actions.dart';
import '../../../theme/theme.dart';
import '../../../widgets/tile.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// Every action of the robot, in its groups (gait, posture, ...), three to a row.
class ActionDrawer extends StatelessWidget {
  const ActionDrawer({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final groups = c.offer.moreActions;
    final basic = c.offer.basicActions;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    // three to a row, filling the drawer
    Widget grid(List<RobotAction> actions) => LayoutBuilder(
      builder: (context, box) {
        final tileWidth = ((box.maxWidth - 2 * 6) / 3).floorToDouble();
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final action in actions)
              Tile(
                icon: action.icon,
                glyph: action.gait?.glyph,
                label: action.label(language),
                width: tileWidth,
                height: 54,
                busy: c.busy.contains(action.name),
                onPressed: connected
                    ? () {
                        c.closeActions();
                        c.runAction(action);
                      }
                    : null,
              ),
          ],
        );
      },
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
