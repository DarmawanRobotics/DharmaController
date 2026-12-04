import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// Recording or patrol state, under the top bar.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.text, required this.color, required this.icon});

  final String text;
  final Color color;
  final IconData icon;

  /// The pill for what the robot does now, or null when it neither records nor patrols.
  static StatusPill? of(DriveController c) {
    final s = c.s;
    final client = c.client;
    final state = client.state;
    final since = c.recordingSince;
    final String text;
    final Color color;
    final IconData icon;
    if (state.recording && since != null) {
      final elapsed = DateTime.now().difference(since);
      String two(int value) => value.toString().padLeft(2, '0');
      text = [
        '${s.t('rec')} ${two(elapsed.inMinutes)}:${two(elapsed.inSeconds % 60)}',
        if (c.marks.isNotEmpty) s.t('stop_count', {'n': c.marks.length}),
      ].join('  ·  ');
      color = Palette.stop;
      icon = Icons.fiber_manual_record_rounded;
    } else if (state.nav != 'NAV_INACTIVE') {
      final label = s.navLabel(state.nav);
      text = state.navMessage.isEmpty ? label : '$label  ·  ${state.navMessage}';
      color = switch (state.nav) {
        'FOLLOWING' || 'JOINING' || 'APPROACHING' || 'DWELLING' => Palette.auto,
        'GOAL_REACHED' => Palette.ok,
        'PAUSED' || 'NO_PATH' || 'TF_UNAVAILABLE' => Palette.caution,
        _ => Palette.stop,
      };
      icon = Icons.route_rounded;
    } else {
      return null;
    }
    return StatusPill(text: text, color: color, icon: icon);
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      color: Palette.veil.withAlpha(0xE6),
      border: color.withValues(alpha: 0.5),
      radius: Shape.control,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: Txt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
