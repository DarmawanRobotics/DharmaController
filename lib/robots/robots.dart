/// The robots and the handheld controllers this app drives.
///
/// Every robot runs the same receiver (`teleop_udp_node`, teleop protocol v1) with the same
/// token. What differs (address, cameras, actions) is in assets/robots.json; each address can
/// be changed in the admin settings (tap the version three times on the start screen).
library;

export 'controller.dart';
export 'robot_catalog.dart';
export 'robot_profile.dart';
