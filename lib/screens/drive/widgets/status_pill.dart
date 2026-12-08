import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// Recording, mapping or patrol state, under the top bar.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.text, required this.color, required this.icon});

  final String text;
  final Color color;
  final IconData icon;

  /// The pill for what the robot does now, or null when it neither records, maps nor patrols. A
  /// patrol under way wins over a mapping (its end is on the bar then), a recording over both.
  static StatusPill? of(DriveController c) {
    final s = c.s;
    final client = c.client;
    final state = client.state;
    final since = c.recordingSince;
    final mapping = state.mapping;
    final patrolling = !DriveController.idleNav.contains(state.nav) || state.navPaused;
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
    } else if (mapping != null && !patrolling) {
      return _mapping(c, mapping);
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

  /// The site being mapped and how far (the area, the scans taken in, those refused), once the
  /// mapper said. A robot not in REMOTE turns it to a warning, and so do refused scans for a few
  /// seconds after their count rose (the mapper refuses some whenever a correction runs).
  static StatusPill _mapping(DriveController c, MappingState mapping) {
    final s = c.s;
    final area = mapping.area;
    final rejected = mapping.rejected ?? 0;
    final remote = c.client.state.remote;
    final text = [
      mapping.heard
          ? s.t('mapping_pill', {
              'site': mapping.site,
              'area': area == null ? '–' : area.round(),
              'scans': mapping.scans ?? 0,
            })
          : s.t('mapping_pill_start', {'site': mapping.site}),
      if (rejected > 0) s.t('mapping_rejected', {'n': rejected}),
      if (!remote) s.t('mapping_remote_hint'),
    ].join('  ·  ');
    final warn = !remote || c.rejectedScans.recent(DateTime.now());
    return StatusPill(
      text: text,
      color: warn ? Palette.caution : Palette.remote,
      icon: warn ? Icons.warning_amber_rounded : Icons.map_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      color: Palette.veil.withAlpha(0xE6),
      border: color.withValues(alpha: 0.5),
      radius: Shape.control,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Gap.s),
          Flexible(
            child: Text(
              text,
              style: Txt.label.copyWith(fontSize: 14),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
