import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../l10n/l10n.dart' show categoryLabel;
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';
import 'figure.dart';
import 'path_shift_chip.dart';

/// One quiet line of figures along the bottom of the view: over the map the trip (hold to
/// reset) and the lidar, over the camera what it sees (the AI's last finding, people); NeuPAN
/// and the lane it drives beside the route first in both while it drives, the robot's computer
/// at the end of both.
class InfoStrip extends StatelessWidget {
  const InfoStrip({super.key, required this.c, required this.mapMain, required this.onOpenPatrol});

  final DriveController c;

  /// The map is the big view (else the camera).
  final bool mapMain;
  final VoidCallback onOpenPatrol;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final state = client.state;
    final trip = state.trip;
    final load = state.load;
    final loadText = load == null ? null : loadLine(load);
    final people = state.people;
    final inspection = state.inspection;
    final last = inspection?.last;
    final language = s.settings.language;
    final items = <Widget>[
      ?_neupan(),
      ?_neupanLane(),
      if (mapMain && s.settings.showTrip && trip != null)
        GestureDetector(
          key: const ValueKey('trip'),
          behavior: HitTestBehavior.opaque,
          onLongPress: (client.welcome?.has('trip_reset') ?? false) ? c.resetTrip : null,
          child: Figure(
            Icons.route_rounded,
            '${formatDistance(trip.distance)} · ${formatDuration(trip.movingSeconds)} · '
            '${trip.speed.toStringAsFixed(2)} m/s',
          ),
        ),
      if (mapMain && client.lidarEnabled && client.lidarCount > 0)
        Figure(
          Icons.radar_rounded,
          s.t('lidar_stats', {
            'n': client.lidarCount >= 1000
                ? '${(client.lidarCount / 1000).toStringAsFixed(1)}k'
                : '${client.lidarCount}',
            'hz': client.lidarHz.toStringAsFixed(client.lidarHz < 10 ? 1 : 0),
          }),
        ),
      if (!mapMain && inspection != null && inspection.on)
        GestureDetector(
          key: const ValueKey('ai'),
          behavior: HitTestBehavior.opaque,
          onTap: (client.welcome?.has('inspection_set') ?? false) ? onOpenPatrol : null,
          child: last == null || inspection.state != 'running'
              ? Figure(Icons.visibility_rounded, s.t('act_inspection'))
              : Figure(
                  last.clear ? Icons.check_circle_rounded : Icons.report_rounded,
                  [
                    'AI',
                    last.clear ? s.t('cat_none') : categoryLabel(language, last.category),
                    if (last.age != null) s.t('ago_s', {'n': last.age!}),
                  ].join(' · '),
                  color: last.clear ? Palette.ok : (last.reported ? Palette.stop : Palette.caution),
                ),
        ),
      if (!mapMain && people != null && people.on && people.state == 'running')
        Figure(
          Icons.person_rounded,
          people.count == null
              ? s.t('people_waiting')
              : (people.count == 1 ? s.t('person_one') : s.t('people_count', {'n': people.count!})),
          color: (people.count ?? 0) > 0 ? Palette.caution : Palette.text,
        ),
      if (s.settings.showLoad && loadText != null)
        Figure(
          Icons.memory_rounded,
          loadText.$1,
          color: loadText.$2 ? Palette.caution : Palette.text,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 16, runSpacing: 2, children: items);
  }

  /// NeuPAN while it drives the routes, over both views: how long its last optimisation took
  /// (amber above 100 ms) and the nearest obstacle, or that it holds the robot. Nothing from a
  /// robot whose welcome does not offer it.
  Widget? _neupan() {
    final neupan = client.state.neupan;
    if (neupan == null || !PathControllers.of(client.welcome, client.state).neupan) return null;
    const key = ValueKey('neupan');
    if (!neupan.ok) {
      return Figure(
        Icons.pan_tool_rounded,
        s.t('neupan_holding'),
        key: key,
        color: Palette.caution,
      );
    }
    final ms = neupan.solveMs;
    final nearest = neupan.minDistance;
    return Figure(
      Icons.alt_route_rounded,
      [
        ms == null ? 'NeuPAN' : 'NeuPAN ${ms.round()} ms',
        if (nearest != null) s.t('neupan_nearest', {'d': nearest.toStringAsFixed(2)}),
      ].join(' · '),
      key: key,
      color: neupan.slow ? Palette.caution : Palette.text,
    );
  }

  /// The lane NeuPAN drives beside the route, next to its figures, while it is off the route:
  /// "NeuPAN 0.50 m kanan" (+ left of the route's way).
  Widget? _neupanLane() {
    final lane = client.state.neupan?.lane;
    if (lane == null || lane == 0) return null;
    if (!PathControllers.of(client.welcome, client.state).neupan) return null;
    return Figure(
      Icons.swap_horiz_rounded,
      s.t('neupan_lane', {'d': besideRoute(s, lane)}),
      key: const ValueKey('neupan-lane'),
    );
  }

  /// The robot computer's load in one line (`CPU 31% · GPU 44% · RAM 47% · 56°C`), and whether
  /// a figure is high: CPU or RAM from 90 %, the hottest zone from 80 °C. RAM in percent when
  /// the robot says, else as gigabytes used of the total.
  static (String, bool) loadLine(SystemLoad load) {
    String pct(double? v) => v == null ? '–' : '${v.round()}%';
    String gb(double v) => v.toStringAsFixed(1);
    final used = load.ramUsed, total = load.ramTotal;
    final ram =
        load.ram ?? (used != null && total != null && total > 0 ? used / total * 100 : null);
    final text = [
      'CPU ${pct(load.cpu)}',
      if (load.gpu != null) 'GPU ${pct(load.gpu)}',
      if (load.ram != null)
        'RAM ${pct(load.ram)}'
      else if (used != null && total != null)
        'RAM ${gb(used)}/${gb(total)} GB',
      if (load.temp != null) '${load.temp!.round()}°C',
    ].join(' · ');
    final high = (load.temp ?? 0) >= 80 || (load.cpu ?? 0) >= 90 || (ram ?? 0) >= 90;
    return (text, high);
  }
}
