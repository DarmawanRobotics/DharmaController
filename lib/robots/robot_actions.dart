import 'package:material_ui/material_ui.dart';

import '../widgets/gait_glyph.dart';

/// How a robot driver command looks on the action rail.
class RobotAction {
  const RobotAction(
    this.name,
    this.icon,
    this.labelId,
    this.labelEn, {
    this.confirm = false,
    this.gait,
  });

  final String name;

  /// Its icon; a gait's tile draws the gait's glyph instead.
  final IconData icon;
  final String labelId;
  final String labelEn;

  /// Ask before running: the robot drops, jumps or changes control.
  final bool confirm;

  /// The gait or the speed gear it switches the robot to.
  final Gait? gait;

  String label(String language) => language == 'id' ? labelId : labelEn;
}

const _known = <RobotAction>[
  RobotAction('stand_up', Icons.accessibility_new_rounded, 'Berdiri', 'Stand up'),
  RobotAction('sit_down', Icons.airline_seat_recline_normal_rounded, 'Duduk', 'Sit down'),
  RobotAction('lie_down', Icons.bed_rounded, 'Rebah', 'Lie down'),
  RobotAction('recovery_stand', Icons.restart_alt_rounded, 'Bangkit', 'Recover'),
  RobotAction('balance_stand_mode', Icons.balance_rounded, 'Seimbang', 'Balance'),
  RobotAction('balance_stand', Icons.balance_rounded, 'Seimbang', 'Balance'),
  RobotAction('move_mode', Icons.directions_walk_rounded, 'Mode jalan', 'Walk mode'),
  RobotAction('lock_mode', Icons.lock_rounded, 'Kunci', 'Lock'),
  RobotAction('damp', Icons.power_settings_new_rounded, 'Lemaskan', 'Damp', confirm: true),
  RobotAction('slow_speed', Icons.speed_rounded, 'Gigi pelan', 'Slow gear', gait: Gait.slow),
  RobotAction('normal_speed', Icons.speed_rounded, 'Gigi normal', 'Normal gear', gait: Gait.normal),
  RobotAction('fast_speed', Icons.fast_forward_rounded, 'Gigi cepat', 'Fast gear', gait: Gait.fast),
  RobotAction(
    'crawl_forward',
    Icons.pets_rounded,
    'Merangkak',
    'Crawl',
    confirm: true,
    gait: Gait.crawl,
  ),
  RobotAction(
    'climbing_high_platform',
    Icons.stairs_rounded,
    'Naik platform',
    'Climb platform',
    confirm: true,
  ),
  RobotAction(
    'hand_stand',
    Icons.sports_gymnastics_rounded,
    'Handstand',
    'Handstand',
    confirm: true,
  ),
  RobotAction('unload_squat', Icons.download_rounded, 'Jongkok', 'Squat', confirm: true),
  RobotAction('hello', Icons.waving_hand_rounded, 'Sapa', 'Hello'),
  RobotAction('stretch', Icons.self_improvement_rounded, 'Peregangan', 'Stretch'),
  RobotAction('dance', Icons.music_note_rounded, 'Joget', 'Dance', confirm: true),
  RobotAction(
    'enter_lab_mode',
    Icons.science_rounded,
    'Masuk mode lab',
    'Lab mode on',
    confirm: true,
  ),
  RobotAction('exit_lab_mode', Icons.science_outlined, 'Keluar mode lab', 'Lab mode off'),
  RobotAction(
    'enter_entertainment_mode',
    Icons.celebration_rounded,
    'Mode hiburan',
    'Fun mode on',
    confirm: true,
  ),
  RobotAction(
    'exit_entertainment_mode',
    Icons.celebration_outlined,
    'Keluar hiburan',
    'Fun mode off',
  ),
  RobotAction('sdk_control_right', Icons.sports_esports_rounded, 'Ambil kendali', 'Take control'),
  // the Dharma driver contract's name (s10_ros2, m20s_ros2: the Navigation usage mode)
  RobotAction('control_right', Icons.sports_esports_rounded, 'Ambil kendali', 'Take control'),
  RobotAction(
    'remote_control_right',
    Icons.settings_remote_rounded,
    'Kendali ke remote',
    'Give to remote',
    confirm: true,
  ),
  // the X30 (x30_driver): stepping in place before it walks, its gaits
  RobotAction('start_stepping', Icons.directions_walk_rounded, 'Mulai melangkah', 'Start stepping'),
  RobotAction('stop_stepping', Icons.front_hand_rounded, 'Berhenti melangkah', 'Stop stepping'),
  RobotAction('torque_control', Icons.fitness_center_rounded, 'Mode torsi', 'Torque stand'),
  RobotAction('gait_walk', Icons.hiking_rounded, 'Jalan', 'Walk', gait: Gait.flat),
  RobotAction('gait_off_road', Icons.terrain_rounded, 'Off-road', 'Off-road', gait: Gait.rough),
  RobotAction('gait_slope', Icons.trending_up_rounded, 'Tanjakan', 'Slope', gait: Gait.slope),
  RobotAction(
    'gait_stair',
    Icons.stairs_rounded,
    'Tangga',
    'Stairs',
    confirm: true,
    gait: Gait.stairs,
  ),
  RobotAction('gait_silent', Icons.volume_off_rounded, 'Senyap', 'Silent', gait: Gait.silent),
  RobotAction('height_normal', Icons.height_rounded, 'Tinggi normal', 'Normal height'),
  RobotAction('height_crawl', Icons.vertical_align_bottom_rounded, 'Rendah', 'Crawl height'),
  // to the charging dock and off it again (the robot walks by itself)
  RobotAction('charge', Icons.ev_station_rounded, 'Ke charger', 'Go charge', confirm: true),
  RobotAction(
    'exit_charge',
    Icons.logout_rounded,
    'Keluar charger',
    'Leave charger',
    confirm: true,
  ),
  // the S10 driver (s10_ros2): its gaits, and onto the dock and off it (both leave navigation
  // mode, so they ask first and stay off the rail)
  RobotAction(
    'flat_gait',
    Icons.directions_walk_rounded,
    'Gait datar',
    'Flat gait',
    gait: Gait.flat,
  ),
  RobotAction('stairs_gait', Icons.stairs_rounded, 'Gait tangga', 'Stairs gait', gait: Gait.stairs),
  RobotAction('dock', Icons.ev_station_rounded, 'Dock bawaan', 'Own dock', confirm: true),
  RobotAction('undock', Icons.logout_rounded, 'Undock bawaan', 'Own undock', confirm: true),
  RobotAction('emergency_stop', Icons.dangerous_rounded, 'Stop motor', 'Motor stop', confirm: true),
  // the vendor's own gaits, which the drivers offer once a test shows the robot keeps obeying
  // Dharma in them: its regular walk (S10 and M20), its regular stairs gait (S10), its high
  // obstacle gait (M20 S)
  RobotAction(
    'basic_gait',
    Icons.directions_walk_rounded,
    'Gait dasar',
    'Basic gait',
    gait: Gait.basic,
  ),
  RobotAction(
    'stairs_regular_gait',
    Icons.stairs_rounded,
    'Gait tangga reguler',
    'Regular stairs gait',
    gait: Gait.regularStairs,
  ),
  RobotAction(
    'high_obstacle_gait',
    Icons.fence_rounded,
    'Gait rintangan tinggi',
    'High obstacle gait',
    gait: Gait.highObstacle,
  ),
];

/// Robot commands that take the robot out of navigation mode: asked first, never on the rail.
const leavesNavigation = {'dock', 'undock'};

final _byName = {for (final action in _known) action.name: action};

/// The catalog entry of a command, or a generic one built from its name. A name that ends in
/// `_gait` or starts with `gait_` is a gait the app does not know yet: it gets the generic gait
/// glyph, so it goes to the gait menu like the known ones, without an app update.
RobotAction robotAction(String name) {
  final known = _byName[name];
  if (known != null) return known;
  final words = name.replaceAll('_', ' ').trim();
  final label = words.isEmpty ? name : words[0].toUpperCase() + words.substring(1);
  final gait = name.endsWith('_gait') || name.startsWith('gait_');
  return RobotAction(name, Icons.bolt_rounded, label, label, gait: gait ? Gait.other : null);
}
