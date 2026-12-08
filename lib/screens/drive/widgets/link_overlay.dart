import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../theme/theme.dart';
import '../../../widgets/glass.dart';
import '../drive_controller.dart';
import 'stop_banner.dart';

/// Over everything while the robot is not connected: waiting for it, or why it cannot be
/// reached and the way on (try again, leave), with a STOP the robot has not confirmed above them.
class LinkOverlay extends StatelessWidget {
  const LinkOverlay({super.key, required this.c, required this.onExit});

  final DriveController c;

  /// Leaves the robot.
  final VoidCallback onExit;

  /// Whether the overlay blurs the whole screen at [status]: the robot refused the session or
  /// cannot be reached. The notices under the blur cannot be read then, so the overlay shows a
  /// STOP the robot has not confirmed itself, and the notices leave it out.
  static bool blurs(LinkStatus status) =>
      status == LinkStatus.denied || status == LinkStatus.busy || status == LinkStatus.unreachable;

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
              color: Palette.veil.withAlpha(0xE6),
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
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
          LinkStatus.denied => s.deniedWords,
          LinkStatus.busy => (s.t('busy'), client.statusDetail),
          _ => (s.t('unreachable'), s.t('unreachable_hint', {'host': client.host})),
        };
        final card = Glass(
          color: Palette.veil.withAlpha(0xF2),
          radius: 22,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.wifi_off_rounded, color: Palette.caution, size: 26),
              const SizedBox(height: 10),
              Text(title, style: Txt.title),
              if (hint.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(hint, style: Txt.body.copyWith(color: Palette.muted)),
              ],
              const SizedBox(height: 16),
              // side by side where they fit, else one above the other: the buttons are sized for
              // a gloved thumb, and the card is at most 400 wide
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  TextButton(onPressed: onExit, child: Text(s.t('disconnect'))),
                  FilledButton(onPressed: client.retry, child: Text(s.t('retry'))),
                ],
              ),
            ],
          ),
        );
        // the picture blurred behind, the reason and the way on in front, and right above them a
        // STOP the robot has not confirmed: sharp over the blur, clear of the card on a short
        // screen too
        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: ColoredBox(
            color: const Color(0x99000000),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (client.unconfirmedStop case final press?)
                      Padding(
                        key: const ValueKey('stop-unconfirmed'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: StopBanner(c: c, press: press),
                      ),
                    card,
                  ],
                ),
              ),
            ),
          ),
        );
    }
  }
}
