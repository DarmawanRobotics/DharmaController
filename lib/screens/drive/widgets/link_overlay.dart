import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';

/// Over everything while the robot is not connected: waiting for it, or why it cannot be
/// reached and the way on (try again, leave).
class LinkOverlay extends StatelessWidget {
  const LinkOverlay({super.key, required this.c, required this.onExit});

  final DriveController c;

  /// Leaves the robot.
  final VoidCallback onExit;

  Services get s => c.s;
  TeleopClient get client => c.client;

  @override
  Widget build(BuildContext context) {
    final name = client.welcome?.name ?? client.host;
    switch (client.status) {
      case LinkStatus.connected:
        return const SizedBox.shrink();
      case LinkStatus.lost:
      case LinkStatus.connecting:
      case LinkStatus.idle:
        final text = client.status == LinkStatus.lost
            ? s.t('link_lost')
            : s.t('connecting_to', {'robot': name});
        return IgnorePointer(
          child: Center(
            child: Glass(
              color: const Color(0xE60B1216),
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Palette.caution),
                  ),
                  const SizedBox(width: 12),
                  Text(text, style: Txt.label),
                ],
              ),
            ),
          ),
        );
      case LinkStatus.denied:
      case LinkStatus.busy:
      case LinkStatus.unreachable:
        final (title, hint) = switch (client.status) {
          LinkStatus.denied => (s.t('denied'), s.t('denied_hint')),
          LinkStatus.busy => (s.t('busy'), client.statusDetail),
          _ => (s.t('unreachable'), s.t('unreachable_hint', {'host': client.host})),
        };
        // the picture blurred behind, the reason and the way on in front
        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: ColoredBox(
            color: const Color(0x99000000),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Glass(
                  color: const Color(0xF20B1216),
                  radius: 22,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.wifi_off_rounded, color: Palette.caution, size: 26),
                      const SizedBox(height: 10),
                      Text(title, style: Txt.title),
                      if (hint.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(hint, style: Txt.body.copyWith(color: Palette.muted)),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(onPressed: onExit, child: Text(s.t('disconnect'))),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(shape: const StadiumBorder()),
                            onPressed: client.retry,
                            child: Text(s.t('retry')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    }
  }
}
