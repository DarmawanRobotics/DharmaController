import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Translucent panel over the video.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.radius = 12,
    Color? color,
    Color? border,
  }) : _color = color,
       _border = border;

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  Color get color => _color ?? Palette.glass;
  final Color? _color;
  Color get border => _border ?? Palette.line;
  final Color? _border;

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
