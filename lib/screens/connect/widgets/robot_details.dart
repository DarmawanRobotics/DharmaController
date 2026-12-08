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
/// (Wi-Fi, robot, link), what to do about it (three lines, whole), and the connect button (a
/// glove high). On a [short] screen (a Retroid's 375) the name is smaller and the gaps tighter,
/// so that all of it keeps its size.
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
    this.short = false,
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

  /// Little height for it: a smaller name, tighter gaps.
  final bool short;

  /// The message's letters and lines.
  static const _messageSize = 14.0, _messageLine = 1.35;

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
            style: Txt.micro.copyWith(color: Palette.auto, letterSpacing: 2),
          ),
        ),
        SizedBox(height: short ? Gap.xs : Gap.s),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            robot.name,
            style: Txt.display.copyWith(fontSize: short ? 38 : 48, letterSpacing: 0.2, height: 1),
          ),
        ),
        SizedBox(height: short ? Gap.s : Gap.m),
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
        SizedBox(height: short ? Gap.m : 22),
        LinkStepper(
          steps: [(wifi, s.t('step_wifi')), (found, s.t('step_robot')), (link, s.t('step_link'))],
        ),
        SizedBox(height: short ? Gap.s : Gap.m),
        // three lines: a refusal or a hint is whole, and the button below stays put
        SizedBox(
          height: 3 * _messageSize * _messageLine,
          child: Text(
            message,
            key: const ValueKey('connect-message'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: Txt.body.copyWith(
              color: messageColor,
              fontSize: _messageSize,
              height: _messageLine,
            ),
          ),
        ),
        SizedBox(height: short ? Gap.xs : 10),
        ConnectButton(
          connecting: connecting,
          label: connecting ? s.t('cancel') : (failed ? s.t('retry') : s.t('connect')),
          onPressed: connecting ? onCancel : onConnect,
        ),
      ],
    );
  }
}
