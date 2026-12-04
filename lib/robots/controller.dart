import 'package:material_ui/material_ui.dart';

/// The handheld in the operator's hands; it decides which sticks drive.
enum Controller {
  /// Any Android phone or tablet: the sticks on the touch screen (and the keyboard on a desktop).
  phone,

  /// Retroid Pocket: its own sticks and buttons, as a gamepad.
  retroid,

  /// Skydroid G12: its sticks and keys through Skydroid's RC SDK.
  g12,
}

extension ControllerInfo on Controller {
  String get label => switch (this) {
    Controller.phone => 'HP / Tablet',
    Controller.retroid => 'Retroid Pocket',
    Controller.g12 => 'Skydroid G12',
  };

  /// Short name sent to the robot as the handheld's name.
  String get shortName => switch (this) {
    Controller.phone => 'Phone',
    Controller.retroid => 'Retroid',
    Controller.g12 => 'G12',
  };

  IconData get icon => switch (this) {
    Controller.phone => Icons.smartphone_rounded,
    Controller.retroid => Icons.sports_esports_rounded,
    Controller.g12 => Icons.settings_remote_rounded,
  };
}

/// The handheld this app runs on, from what Android calls it ([model]: manufacturer and model)
/// and what Skydroid's SDK recognizes ([skydroidDevice]: none without the SDK, UNKNOWN on a
/// device it does not know).
Controller detectController({required String model, required String skydroidDevice}) {
  final name = model.toLowerCase();
  if (!const {'', 'none', 'unknown'}.contains(skydroidDevice.toLowerCase())) return Controller.g12;
  if (name.contains('skydroid') || RegExp(r'\b[gh](1[0-9]|20|30)(pro)?\b').hasMatch(name)) {
    return Controller.g12;
  }
  if (name.contains('retroid')) return Controller.retroid;
  return Controller.phone;
}
