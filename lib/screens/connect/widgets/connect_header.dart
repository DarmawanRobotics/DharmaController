import 'package:material_ui/material_ui.dart';

import '../../../app/branding.dart';
import '../../../app/services.dart';
import '../../../robots/robots.dart';
import '../../../theme/theme.dart';
import 'header_pill.dart';

/// The top line of the start screen: the vendor's logo and name, the network this handheld is on
/// and which handheld it is.
class ConnectHeader extends StatelessWidget {
  const ConnectHeader({super.key, required this.services, required this.local});

  final Services services;

  /// This handheld's addresses; empty when it is on no network.
  final List<String> local;

  @override
  Widget build(BuildContext context) {
    final s = services;
    final controller = s.settings.controller;
    final brand = s.settings.brand;
    return Row(
      children: [
        VendorLogo(path: brand.logo, size: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            brand.headerWord,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.title.copyWith(fontSize: 14, letterSpacing: 3.2),
          ),
        ),
        const SizedBox(width: 12),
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
