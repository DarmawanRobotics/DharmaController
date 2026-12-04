import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/robot_finder.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../robots/robots.dart';
import '../../../theme/theme.dart';
import 'connect_button.dart';
import 'link_stepper.dart';
import 'robot_fact.dart';

/// The robot this handheld drives, in words: its name and facts, how far the connection got
/// (Wi-Fi, robot, link), what to do about it, and the connect button.
class RobotDetails extends StatelessWidget {
  const RobotDetails({
    super.key,
    required this.services,
    required this.robot,
    required this.host,
    required this.beacon,
    required this.local,
    required this.connecting,
    required this.auto,
    required this.onConnect,
    required this.onCancel,
  });

  final Services services;
  final RobotProfile robot;

  /// Where the robot answers, and what it said there (null while it does not answer).
  final String host;
  final Beacon? beacon;

  /// This handheld's addresses; empty when it is on no network.
  final List<String> local;

  /// The app is connecting now.
  final bool connecting;

  /// The app tries again by itself.
  final bool auto;
  final VoidCallback onConnect;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final s = services;
    final settings = s.settings;
    final client = s.client;
    final subnet = subnetOf(host);
    final onNetwork = host == '127.0.0.1' || local.any((a) => subnetOf(a) == subnet);
    final status = client.status;
    final failed =
        !connecting &&
        const {LinkStatus.unreachable, LinkStatus.denied, LinkStatus.busy}.contains(status);
    final battery = beacon?.battery;
    final inUseBy = beacon?.inUseBy ?? '';

    final wifi = onNetwork ? LinkStep.done : LinkStep.warn;
    final found = beacon != null ? LinkStep.done : (connecting ? LinkStep.busy : LinkStep.waiting);
    final link = connecting ? LinkStep.busy : (failed ? LinkStep.failed : LinkStep.waiting);
    final message = connecting
        ? s.t('connecting_to', {'robot': robot.name})
        : switch (status) {
            LinkStatus.denied => '${s.deniedWords.$1}. ${s.deniedWords.$2}',
            LinkStatus.busy =>
              client.statusDetail.isEmpty ? s.t('busy') : '${s.t('busy')}: ${client.statusDetail}',
            LinkStatus.unreachable => auto ? s.t('unreachable_retrying') : s.t('unreachable'),
            _ =>
              !onNetwork
                  ? s.t(local.isEmpty ? 'step_wifi_none' : 'step_wifi_other')
                  : (beacon == null ? s.t('step_robot_wait') : s.t('ready_to_connect')),
          };
    final messageColor = failed ? Palette.stop : (onNetwork ? Palette.muted : Palette.caution);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: Palette.auto.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(Shape.chip),
            border: Border.all(color: Palette.auto.withValues(alpha: 0.35)),
          ),
          child: Text(
            robot.maker.toUpperCase(),
            style: Txt.micro.copyWith(fontSize: 10.5, color: Palette.auto, letterSpacing: 2),
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Palette.tint, Palette.shine],
            ).createShader(rect),
            child: Text(
              robot.name,
              style: Txt.display.copyWith(fontSize: 48, letterSpacing: 0.2, height: 1),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RobotFact(icon: Icons.lan_outlined, text: host),
            // whether what is said to this robot will be sealed
            RobotFact(
              icon: settings.key.isEmpty ? Icons.lock_open_rounded : Icons.lock_rounded,
              text: s.t(settings.key.isEmpty ? 'link_clear' : 'link_sealed'),
              color: settings.key.isEmpty ? Palette.muted : Palette.ok,
            ),
            if (battery != null) BatteryFact(percent: battery),
            if (inUseBy.isNotEmpty)
              RobotFact(
                icon: Icons.person_rounded,
                text: s.t('in_use_by', {'who': inUseBy}),
                color: Palette.caution,
              ),
            RobotFact(
              icon: settings.chosenRobot == null
                  ? Icons.wifi_find_rounded
                  : Icons.push_pin_outlined,
              text: settings.chosenRobot == null ? s.t('robot_from_wifi') : s.t('robot_set'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        LinkStepper(
          steps: [(wifi, s.t('step_wifi')), (found, s.t('step_robot')), (link, s.t('step_link'))],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 34,
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Txt.body.copyWith(color: messageColor, fontSize: 14),
          ),
        ),
        const SizedBox(height: 10),
        ConnectButton(
          connecting: connecting,
          label: connecting ? s.t('cancel') : (failed ? s.t('retry') : s.t('connect')),
          onPressed: connecting ? onCancel : onConnect,
        ),
      ],
    );
  }
}
