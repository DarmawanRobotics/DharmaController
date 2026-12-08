import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/estop_button.dart';
import '../../../widgets/tile.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// STOP, the robot's basic actions, the gait menu and More, in a see-through column. While the
/// robot's own charging program has the robot, the ones that move it are off.
class ActionRail extends StatelessWidget {
  const ActionRail({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final basic = c.offer.railActions;
    final gaits = c.offer.gaits;
    // the drawer has something the rail does not: the robot's other actions, a basic one that
    // gave its place to the gait menu, or the charging
    final drawer =
        c.offer.moreActions.isNotEmpty ||
        c.offer.basicActions.length > basic.length ||
        c.offersDocking;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    final locked = c.dockLocked;
    final gait = gaits.where((g) => g.name == c.lastGait).firstOrNull ?? gaits.firstOrNull;
    return Container(
      decoration: glassBox(s.settings.panelOpacity),
      child: LayoutBuilder(
        builder: (context, box) {
          // the tiles share what STOP leaves, up to a glove's 56 each; on a short screen they
          // stay all in view (five on a Retroid get about 33 each) rather than scroll
          const stop = 50.0, pad = 7.0, gap = 4.0;
          final count = basic.length + (gaits.isEmpty ? 0 : 1) + (drawer ? 1 : 0);
          final room = box.maxHeight - 2 * pad - 2 - stop - 8 - gap * math.max(0, count - 1);
          final tile = count == 0 ? 40.0 : (room / count).clamp(30.0, Hit.glove);
          // STOP stays outside the scrolling tiles: a finger that slides on it must not scroll
          return Column(
            children: [
              const SizedBox(height: pad),
              EStopButton(
                engaged: client.state.estop,
                onPressed: () => c.estop(StopSource.screen),
                size: stop,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: pad),
                  child: Column(
                    children: [
                      for (final (i, action) in basic.indexed) ...[
                        if (i > 0) const SizedBox(height: gap),
                        Tile(
                          icon: action.icon,
                          glyph: action.gait?.glyph,
                          label: action.label(language),
                          width: 56,
                          height: tile,
                          framed: false,
                          busy: c.busy.contains(action.name),
                          onPressed: connected && !c.waits(action)
                              ? () => c.runAction(action)
                              : null,
                        ),
                      ],
                      if (gait != null) ...[
                        if (basic.isNotEmpty) const SizedBox(height: gap),
                        Tile(
                          key: const ValueKey('rail-gaits'),
                          icon: gait.icon,
                          glyph: gait.gait?.glyph,
                          label: s.t('gait_menu'),
                          width: 56,
                          height: tile,
                          framed: false,
                          active: c.gaitsOpen,
                          busy: gaits.any((g) => c.busy.contains(g.name)),
                          // locked: it still closes when open
                          onPressed: locked && !c.gaitsOpen ? null : c.toggleGaits,
                        ),
                      ],
                      if (drawer) ...[
                        if (basic.isNotEmpty || gait != null) const SizedBox(height: gap),
                        Tile(
                          icon: c.actionsOpen ? Icons.close_rounded : Icons.apps_rounded,
                          label: s.t(c.actionsOpen ? 'close' : 'actions_more'),
                          width: 56,
                          height: tile,
                          framed: false,
                          active: c.actionsOpen,
                          tint: Palette.auto,
                          onPressed: c.toggleActions,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
