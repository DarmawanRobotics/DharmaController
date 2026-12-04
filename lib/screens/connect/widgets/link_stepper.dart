import 'package:flutter/material.dart';

import '../../../theme/theme.dart';

enum LinkStep { done, busy, waiting, warn, failed }

/// Wi-Fi, robot, connection as three nodes on a line that fills as each is reached.
class LinkStepper extends StatelessWidget {
  const LinkStepper({super.key, required this.steps});

  final List<(LinkStep, String)> steps;

  static Color _color(LinkStep step) => switch (step) {
    LinkStep.done => Palette.ok,
    LinkStep.busy => Palette.auto,
    LinkStep.warn => Palette.caution,
    LinkStep.failed => Palette.stop,
    LinkStep.waiting => const Color(0xFF3A4A52),
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, (step, label)) in steps.indexed) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(1),
                  gradient: LinearGradient(colors: [_color(steps[i - 1].$1), _color(step)]),
                ),
              ),
            ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _node(step),
              const SizedBox(height: 6),
              Text(
                label,
                style: Txt.label.copyWith(
                  fontSize: 12.5,
                  color: step == LinkStep.waiting ? Palette.muted : Palette.text,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _node(LinkStep step) {
    final color = _color(step);
    final icon = switch (step) {
      LinkStep.done => Icons.check_rounded,
      LinkStep.warn => Icons.priority_high_rounded,
      LinkStep.failed => Icons.close_rounded,
      _ => null,
    };
    return SizedBox.square(
      dimension: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: step == LinkStep.waiting ? Colors.transparent : color.withValues(alpha: 0.18),
              border: Border.all(color: color, width: 1.6),
            ),
          ),
          if (step == LinkStep.busy)
            const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: Palette.auto),
            ),
          if (icon != null) Icon(icon, size: 14, color: color),
        ],
      ),
    );
  }
}
