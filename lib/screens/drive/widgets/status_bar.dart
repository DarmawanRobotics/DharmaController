import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/build_probe.dart';
import '../../../widgets/priority_row.dart';
import '../../../widgets/signal_bars.dart';
import '../../../widgets/status_cell.dart';
import '../../../widgets/toast.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';

/// In the middle of the top: link signal and ping, localization, the active site (a robot with
/// sites), protective field, health, the robot's internet and its battery (what is left of it,
/// its temperature). On a narrow screen whole cells go, the least needed first (health, field,
/// site, localization, internet, signal; the battery stays), so the rest keep their size. As
/// tall as a finger: its plate is [plateInset] shorter at the top and the bottom.
class StatusBar extends StatelessWidget {
  const StatusBar({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  /// How much of the bar's height its plate leaves free above and below: the cells take the
  /// taps there too.
  static const plateInset = 2.0;

  /// Everything the bar shows of the link and the robot, as plain values: the drive screen builds
  /// the bar again only when this changes, not for a state that only moved the robot. The battery
  /// estimate takes in every reading through it, as the bar did when it was built per state.
  static Object? pick(DriveController c) {
    final client = c.client;
    final state = client.state;
    final net = state.net;
    final battery = state.battery;
    return (
      client.rttMs?.round(),
      client.signal,
      (client.loss * 100).round(),
      state.localization,
      state.localizationKind,
      state.localizationTagName,
      state.site,
      state.field,
      state.speedScale,
      c.avoidanceOff,
      state.healthOk,
      state.healthIssues.join('\n'),
      (net?.online, net?.poor, net?.ms?.round()),
      (battery?.percent?.round(), battery?.temperature?.round()),
      c.battery.minutesLeft(battery)?.round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    BuildProbe.hit('drive.top');
    final state = client.state;
    final rtt = client.rttMs;
    final signal = client.signal;
    final lossPct = (client.loss * 100).round();
    final net = state.net;
    final field = state.field;
    final battery = state.battery;
    final pct = battery?.percent;
    final batteryColor = pct == null
        ? Palette.muted
        : (pct < 20 ? Palette.stop : (pct < 35 ? Palette.caution : Palette.text));
    final left = _batteryLeft(battery);

    // each cell with how much it matters on a narrow screen: the lowest goes first
    final cells = <(int, Widget)>[
      (
        5,
        StatusCell(
          label: s.t('bar_signal'),
          value: CellValue(
            lead: SignalBars(level: signal, color: signal >= 2 ? Palette.ok : Palette.caution),
            text: [
              rtt == null ? '-- ms' : '${rtt.round()} ms',
              if (lossPct >= 2) '$lossPct%',
            ].join('  '),
          ),
        ),
      ),
      (3, _localizationCell(state)),
      if (state.site case final site?) (2, _siteCell(site)),
      if (field != null) (1, _fieldCell(field, avoidanceOff: c.avoidanceOff)),
      if (state.healthOk == false)
        (
          0,
          StatusCell(
            label: s.t('bar_health'),
            onTap: () => c.show(
              Toast(
                state.healthIssues.isEmpty ? s.t('health_issues') : state.healthIssues.join(', '),
                color: Palette.caution,
                icon: Icons.health_and_safety_rounded,
              ),
            ),
            value: CellValue(
              lead: StatusLight(color: Palette.caution, size: 8),
              text: s.t('health_issues'),
            ),
          ),
        ),
      if (net != null)
        (
          4,
          StatusCell(
            label: s.t('bar_net'),
            value: CellValue(
              lead: StatusLight(
                color: !net.online ? Palette.stop : (net.poor ? Palette.caution : Palette.ok),
                size: 8,
              ),
              text: net.online ? '${(net.ms ?? 0).round()} ms' : 'OFFLINE',
            ),
          ),
        ),
      (
        6,
        StatusCell(
          label: s.t('bar_battery'),
          value: CellValue(
            lead: StatusLight(
              color: batteryColor == Palette.text ? Palette.ok : batteryColor,
              size: 8,
            ),
            text: [
              pct == null ? '--%' : '${pct.round()}%',
              left ?? '--',
              if (battery?.temperature != null) '${battery!.temperature!.round()}°C',
            ].join(' · '),
          ),
        ),
      ),
    ];

    return Center(
      child: Stack(
        children: [
          // the plate, a little shorter than the cells, which take a whole finger's height
          Positioned.fill(
            top: plateInset,
            bottom: plateInset,
            child: DecoratedBox(decoration: glassBox(s.settings.panelOpacity)),
          ),
          PriorityRow(
            key: const ValueKey('status-cells'),
            priorities: [for (final (priority, _) in cells) priority],
            divider: Palette.line,
            children: [for (final (_, cell) in cells) cell],
          ),
        ],
      ),
    );
  }

  /// What is left of the battery, in words.
  String? _batteryLeft(Battery? battery) {
    final minutes = c.battery.minutesLeft(battery);
    if (minutes == null) return null;
    final m = minutes.round();
    return m >= 60
        ? s.t('left_h', {'h': m ~/ 60, 'm': (m % 60).toString().padLeft(2, '0')})
        : s.t('left_m', {'m': m});
  }

  /// Localization source: start pose (identity), AprilTag, RViz pose or none; tap for details.
  /// A tag of the site shows by its name, never its frame (`tag:tag36h11:5`: "Tag Lobby door").
  Widget _localizationCell(RobotState state) {
    final kind = state.localizationKind;
    final (color, icon) = switch (kind) {
      'tag' => (Palette.ok, Icons.qr_code_2_rounded),
      'pose' => (Palette.ok, Icons.ads_click_rounded),
      'start' => (Palette.caution, Icons.home_rounded),
      'other' => (Palette.ok, Icons.my_location_rounded),
      _ => (Palette.stop, Icons.location_disabled_rounded),
    };
    final name = state.localizationTagName;
    // a long name is cut short: the bar keeps room for the other cells
    final label = name == null
        ? s.t('loc_$kind')
        : s.t('loc_tag_named', {'tag': name.length > 12 ? '${name.substring(0, 11)}…' : name});
    final detail = switch (kind) {
      'none' => s.t('not_localized'),
      _ when name != null => s.t('loc_tag_named', {'tag': name}),
      _ => state.localization,
    };
    return StatusCell(
      label: s.t('bar_loc'),
      onTap: () => c.show(Toast(detail, color: color, icon: icon)),
      value: CellValue(
        lead: StatusLight(color: color, size: 8),
        text: label,
      ),
    );
  }

  /// The active site (none: a caution, nothing can be patrolled); tap for its whole name.
  Widget _siteCell(String site) {
    final none = site.isEmpty;
    // a long name is cut short: the bar keeps room for the other cells
    final shown = site.length > 16 ? '${site.substring(0, 15)}…' : site;
    return StatusCell(
      label: s.t('cell_site'),
      onTap: () => c.show(
        Toast(
          none ? s.t('site_cell_none') : s.t('site_cell_toast', {'site': site}),
          color: none ? Palette.caution : Palette.ok,
          icon: Icons.location_city_rounded,
        ),
      ),
      value: CellValue(
        lead: StatusLight(color: none ? Palette.caution : Palette.ok, size: 8),
        text: none ? s.t('site_none') : shown,
      ),
    );
  }

  /// Protective field: clear, slowed, blocked, no scan, off; red while obstacle avoidance is off
  /// in REMOTE (also when the warnings over the screen are off).
  Widget _fieldCell(String field, {required bool avoidanceOff}) {
    final (color, key) = switch (field) {
      _ when avoidanceOff => (Palette.stop, 'act_avoid_off'),
      'clear' => (Palette.ok, 'field_clear'),
      'limited' => (Palette.caution, 'field_limited'),
      'stop' => (Palette.stop, 'field_stop'),
      'stale' || 'blind' => (Palette.caution, 'field_stale'),
      _ => (Palette.muted, 'field_off'),
    };
    // slowed: by how much, when the robot says
    final scale = client.state.speedScale;
    final text = key == 'field_limited' && scale != null && scale >= 0 && scale < 1
        ? s.t('field_limited_to', {'p': (scale * 100).round()})
        : s.t(key);
    return StatusCell(
      label: s.t('bar_field'),
      onTap: () => c.show(Toast(text, color: color, icon: Icons.shield_rounded)),
      value: CellValue(
        lead: StatusLight(color: color, size: 8),
        text: text,
      ),
    );
  }
}
