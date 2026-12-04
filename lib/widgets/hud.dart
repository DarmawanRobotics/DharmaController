import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Translucent panel over the video.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.radius = 12,
    this.color = Palette.glass,
    this.border = Palette.line,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color color;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Three rising bars for link quality (0..3 lit).
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.level, required this.color});

  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 3.5,
            height: 6.0 + i * 4,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: i < level ? color : Palette.line,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
      ],
    );
  }
}

/// Message shown briefly under the icons.
class Toast {
  const Toast(this.text, {this.color = Palette.text, this.icon});

  final String text;
  final Color color;
  final IconData? icon;
}

class ToastView extends StatelessWidget {
  const ToastView({super.key, required this.toast});

  final Toast toast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
      decoration: BoxDecoration(
        color: const Color(0xE60B1216),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: toast.color.withValues(alpha: 0.35)),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (toast.icon != null) ...[
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: toast.color.withValues(alpha: 0.18),
              ),
              child: Icon(toast.icon, size: 14, color: toast.color),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(toast.text, style: Txt.label, maxLines: 3, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
