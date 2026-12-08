import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/estop_button.dart';
import '../../../widgets/tile.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// STOP, the robot's four basic actions and More, in a see-through column.
class ActionRail extends StatelessWidget {
  const ActionRail({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final basic = c.offer.basicActions;
    final more = c.offer.moreActions;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    return Container(
      decoration: glassBox(s.settings.panelOpacity),
      child: LayoutBuilder(
        builder: (context, box) {
          // the tiles share what STOP leaves, 30 to 46 px each
          const stop = 50.0, pad = 7.0, gap = 4.0;
          final count = basic.length + (more.isEmpty ? 0 : 1);
          final room = box.maxHeight - 2 * pad - 2 - stop - 8 - gap * math.max(0, count - 1);
          final tile = count == 0 ? 40.0 : (room / count).clamp(30.0, 46.0);
          // STOP stays outside the scrolling tiles: a finger that slides on it must not scroll
          return Column(
            children: [
              const SizedBox(height: pad),
              EStopButton(engaged: client.state.estop, onPressed: c.estop, size: stop),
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
                          onPressed: connected ? () => c.runAction(action) : null,
                        ),
                      ],
                      if (more.isNotEmpty) ...[
                        if (basic.isNotEmpty) const SizedBox(height: gap),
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
