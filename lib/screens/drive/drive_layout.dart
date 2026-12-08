import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../theme/theme.dart';

/// Room the floating status bar, the bottom bar and the rail take at the edges of the view.
abstract final class DriveLayout {
  static const topHeight = 52.0;
  static const bottomHeight = 62.0;
  static const railWidth = 80.0;
}

/// What the see-through panels are made of, as solid as the settings say ([opacity], 0 to 1), and
/// never less than [AppSettings.minPanelOpacity]: their words stay readable on a bright picture.
Color glassColor(double opacity) =>
    Palette.veil.withValues(alpha: opacity.clamp(AppSettings.minPanelOpacity, 1.0));

/// A panel over the view: a plate with a firm edge, so it stands off a bright map as well.
BoxDecoration glassBox(double opacity, [double radius = Shape.panel]) => BoxDecoration(
  color: glassColor(opacity),
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: Palette.edge),
);
