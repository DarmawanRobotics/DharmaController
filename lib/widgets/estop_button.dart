import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The software e-stop as an industrial mushroom button: red on a yellow collar.
class EStopButton extends StatelessWidget {
  const EStopButton({super.key, required this.onPressed, required this.engaged, this.size = 58});

  final VoidCallback onPressed;
  final bool engaged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Emergency stop',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // on the finger going down, not on its release: a stop must not wait, nor be lost when
        // the finger slides off
        onTapDown: (_) {
          HapticFeedback.heavyImpact();
          onPressed();
        },
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.08),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFFF5CD47), // safety yellow, whatever the look
            boxShadow: [
              BoxShadow(
                color: Palette.stop.withValues(alpha: engaged ? 0.75 : 0.25),
                blurRadius: engaged ? 16 : 6,
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.4),
                colors: [const Color(0xFFFF6B6B), Palette.stop, const Color(0xFFB3191C)],
                stops: const [0, 0.55, 1],
              ),
              border: Border.all(color: const Color(0x66000000), width: 1.5),
            ),
            alignment: Alignment.center,
            child: Text(
              'STOP',
              style: TextStyle(
                fontFamily: Txt.family,
                fontSize: size * 0.24,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
