import 'package:material_ui/material_ui.dart';

import '../../protocol/messages.dart';
import '../../theme/theme.dart';

/// Colour, icon and label key of the inspection state, for this page and the toolbar button.
({Color color, IconData icon, String key}) inspectionLook(InspectionStatus? status) {
  if (status == null) {
    return (color: Palette.muted, icon: Icons.visibility_off_rounded, key: 'insp_missing');
  }
  return switch (status.state) {
    'running' => (color: Palette.ok, icon: Icons.visibility_rounded, key: 'insp_running'),
    'loading' => (color: Palette.caution, icon: Icons.hourglass_top_rounded, key: 'insp_loading'),
    'error' => (color: Palette.stop, icon: Icons.error_rounded, key: 'insp_error'),
    'off' => (color: Palette.muted, icon: Icons.visibility_off_rounded, key: 'insp_off'),
    _ => (color: Palette.caution, icon: Icons.link_off_rounded, key: 'insp_offline'),
  };
}
