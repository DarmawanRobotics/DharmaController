import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/tile.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// The robot's gaits and speed gears, apart from its actions: one tile each with its glyph, the
/// one switched to last lit. Locked while the robot's own charging program has the robot.
class GaitMenu extends StatelessWidget {
  const GaitMenu({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final gaits = c.offer.gaits;
    final language = s.settings.language;
    final connected = client.status == LinkStatus.connected;
    final locked = c.dockLocked;
    // as tall as its gaits, at the top of its room (scrolling when they need more)
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        decoration: glassBox(
          s.settings.panelOpacity,
        ).copyWith(color: Palette.veil.withValues(alpha: math.max(0.85, s.settings.panelOpacity))),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(s.t('gait_menu_title'), style: Txt.title.copyWith(fontSize: 16)),
                  ),
                  IconButton(
                    onPressed: c.closeGaits,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (locked)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 14, color: Palette.caution),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        s.t('gait_locked'),
                        style: Txt.small.copyWith(color: Palette.caution),
                      ),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: LayoutBuilder(
                builder: (context, box) {
                  // two to a row for a few gaits, three for more
                  final perRow = gaits.length <= 4 ? 2 : 3;
                  final tileWidth = ((box.maxWidth - 24 - (perRow - 1) * 6) / perRow)
                      .floorToDouble();
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final action in gaits)
                          Tile(
                            key: ValueKey('gait-${action.name}'),
                            icon: action.icon,
                            glyph: action.gait?.glyph,
                            label: action.label(language),
                            width: tileWidth,
                            height: 64,
                            active: c.lastGait == action.name,
                            busy: c.busy.contains(action.name),
                            onPressed: connected && !locked
                                ? () {
                                    c.closeGaits();
                                    c.runAction(action);
                                  }
                                : null,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
