/// Commands that belong to the Dharma stack itself (dharma_bridge); everything else in
/// `welcome.commands` is the robot's.
const stackCommands = {
  'set_mode',
  'estop',
  'estop_release',
  'nav_start',
  'nav_stop',
  'nav_pause',
  'nav_resume',
  'record_start',
  'record_stop',
  'mark_stop',
  'load_route',
  'get_route',
  'list_routes',
  'route_info',
  'localize',
  'record_tags',
  'inspection_set',
  'inspection_models',
  'inspection_categories',
  'people_set',
  'nav_speed',
  'trip_reset',
  // routes kept on the robot, a robot driver command by its name, obstacle avoidance in REMOTE
  'delete_route',
  'rename_route',
  'robot_command',
  'remote_avoidance',
  // sites (one per place the robot works): list, switch, map, rename and delete them
  'list_sites',
  'load_site',
  'mapping_start',
  'mapping_save',
  'mapping_stop',
  'rename_site',
  'delete_site',
  // the active site's tags, one at a time: name, marker id and size
  'record_tag',
  'edit_tag',
  'delete_tag',
  // how tags localize the robot: only on `localize` (manual) or by any tag in view (auto)
  'tag_localization',
  // charging from the site's charging point, and a patrol that starts and ends on the dock
  'mark_dock',
  'dock_start',
  'dock_stop',
  'dock_cancel',
  'dock_patrol',
  // the path controller that drives the routes (NeuPAN or the standard one)
  'set_controller',
  // the protective field's size, for this session
  'field_size',
  // the X30's (x30_bridge): not the robot driver's actions
  'dock',
  'undock',
  'recorder_start',
  'recorder_stop',
  'inspect',
  // a pan-tilt-zoom camera (the Lynx S10)
  'ptz_home',
  'ptz_add_pose',
};
