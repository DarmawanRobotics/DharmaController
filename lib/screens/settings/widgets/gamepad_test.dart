import 'package:gamepads/gamepads.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../theme/theme.dart';
import 'stick_dot.dart';

/// The physical gamepad as it is read now: both sticks, the buttons held and its last event.
class GamepadTest extends StatelessWidget {
  const GamepadTest({super.key, required this.services});

  final Services services;

  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final pad = services.gamepad;
    return ListenableBuilder(
      listenable: pad,
      builder: (context, _) {
        final pressed = GamepadButton.values.where(pad.pressed).map((b) => b.name).join('  ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('gamepad_test'), style: Txt.title),
            const SizedBox(height: 8),
            SizedBox(
              height: 74,
              child: Row(
                children: [
                  StickDot(
                    x: pad.axis(GamepadAxis.leftStickX),
                    y: pad.axis(GamepadAxis.leftStickY),
                  ),
                  const SizedBox(width: 12),
                  StickDot(
                    x: pad.axis(GamepadAxis.rightStickX),
                    y: pad.axis(GamepadAxis.rightStickY),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      pressed.isEmpty ? t('gamepad_none') : pressed,
                      style: Txt.small.copyWith(color: Palette.text),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(pad.lastEvent, style: Txt.small),
          ],
        );
      },
    );
  }
}
