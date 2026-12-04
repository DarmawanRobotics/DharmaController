import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// Press and hold to confirm (releasing the e-stop must be deliberate).
class HoldButton extends StatefulWidget {
  const HoldButton({super.key, required this.label, required this.onHeld, this.busy = false});

  final String label;
  final VoidCallback onHeld;
  final bool busy;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            HapticFeedback.mediumImpact();
            widget.onHeld();
            _hold.value = 0;
          }
        });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.busy ? null : (_) => _hold.forward(),
      onTapUp: (_) => _hold.reverse(),
      onTapCancel: () => _hold.reverse(),
      child: AnimatedBuilder(
        animation: _hold,
        builder: (context, child) => Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Shape.control),
            gradient: LinearGradient(
              colors: const [Colors.white, Colors.white, Color(0x33FFFFFF), Color(0x33FFFFFF)],
              stops: [0, _hold.value, _hold.value, 1],
            ),
            border: Border.all(color: Colors.white),
          ),
          child: widget.busy
              ? SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Palette.stop),
                )
              : Text(
                  widget.label,
                  style: Txt.label.copyWith(color: _hold.value > 0.5 ? Palette.stop : Colors.white),
                ),
        ),
      ),
    );
  }
}
