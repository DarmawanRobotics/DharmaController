import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/ptz_pad.dart';
import '../drive_controller.dart';
import 'figure.dart';

/// The PTZ's pan, tilt and zoom, or how far the camera picture is pinched in.
class ZoomFigures extends StatelessWidget {
  const ZoomFigures({super.key, required this.c, required this.mapMain});

  final DriveController c;

  /// The map is the big view (else the camera).
  final bool mapMain;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    if (mapMain) return const SizedBox.shrink();
    if (c.ptzShown) return PtzReadout(status: client.state.ptz, joystick: c.ptz.joy);
    if (c.cameraZoom < 1.05) return const SizedBox.shrink();
    return Text('${c.cameraZoom.toStringAsFixed(1)}×', style: figureStyle(Palette.text, 15));
  }
}
