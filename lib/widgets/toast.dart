import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Message shown briefly under the icons.
class Toast {
  const Toast(this.text, {Color? color, this.icon}) : _color = color;

  final String text;
  Color get color => _color ?? Palette.text;
  final Color? _color;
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
        color: Palette.veil.withAlpha(0xE6),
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
