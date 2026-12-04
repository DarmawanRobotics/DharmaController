import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../robots/robots.dart';
import '../../../theme/theme.dart';
import 'header_pill.dart';

/// The top line of the start screen: the name, the network this handheld is on and which
/// handheld it is.
class ConnectHeader extends StatelessWidget {
  const ConnectHeader({super.key, required this.services, required this.local});

  final Services services;

  /// This handheld's addresses; empty when it is on no network.
  final List<String> local;

  @override
  Widget build(BuildContext context) {
    final s = services;
    final controller = s.settings.controller;
    return Row(
      children: [
        Image.asset('assets/images/logo.png', width: 26, height: 26),
        const SizedBox(width: 10),
        Text('PASHUPATI', style: Txt.title.copyWith(fontSize: 14, letterSpacing: 3.2)),
        const Spacer(),
        HeaderPill(
          icon: local.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
          text: local.isEmpty ? s.t('no_network') : local.first,
          color: local.isEmpty ? Palette.caution : Palette.muted,
        ),
        const SizedBox(width: 8),
        HeaderPill(icon: controller.icon, text: controller.label, color: Palette.muted),
      ],
    );
  }
}
