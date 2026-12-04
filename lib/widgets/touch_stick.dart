import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// A stick on the touch screen for a handheld without physical ones: drag the knob, release and
/// it springs back to the middle. Reports x right +, y up +, each -1..1.
class TouchStick extends StatefulWidget {
  const TouchStick({
    super.key,
    required this.onChanged,
    this.size = 128,
    this.horizontalOnly = false,
    this.label,
  });

  final ValueChanged<Offset> onChanged;
  final double size;

  /// Only left and right (the turn stick).
  final bool horizontalOnly;
  final String? label;

  @override
  State<TouchStick> createState() => _TouchStickState();
}

class _TouchStickState extends State<TouchStick> {
  Offset _value = Offset.zero;

  void _move(Offset local) {
    final radius = widget.size / 2;
    var delta = (local - Offset(radius, radius)) / radius;
    if (widget.horizontalOnly) delta = Offset(delta.dx, 0);
    final length = delta.distance;
    if (length > 1) delta = delta / length;
    setState(() => _value = Offset(delta.dx, -delta.dy));
    widget.onChanged(_value);
  }

  void _release() {
    setState(() => _value = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // the knob follows from the first touch, not only once the finger has moved
      onPanDown: (details) => _move(details.localPosition),
      onPanStart: (details) => _move(details.localPosition),
      onPanUpdate: (details) => _move(details.localPosition),
      onPanEnd: (_) => _release(),
      onPanCancel: _release,
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _StickPainter(_value),
          child: widget.label == null
              ? null
              : Align(
                  alignment: const Alignment(0, 1.32),
                  child: Text(
                    widget.label!.toUpperCase(),
                    style: Txt.micro.copyWith(
                      color: Palette.text.withValues(alpha: 0.7),
                      shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4)],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// A faint ring with tick marks and a see-through knob, so the picture shows through at rest;
/// the knob lights up and casts a glow while held.
class _StickPainter extends CustomPainter {
  _StickPainter(this.value);

  final Offset value;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final active = math.max(value.dx.abs(), value.dy.abs()) > 0.05;
    // every stick is the same round ring; the turn stick's knob just only goes sideways
    final track = RRect.fromRectAndRadius(
      Rect.fromCircle(center: center, radius: radius),
      Radius.circular(radius),
    );
    // the glass
    canvas.drawRRect(
      track,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0x0A000000), Color(0x24000000)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawRRect(
      track,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = active ? Palette.remote.withValues(alpha: 0.7) : const Color(0x40FFFFFF),
    );
    // tick marks where the stick goes
    final tick = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final reachTicks = radius - 12;
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(center + d * reachTicks, center + d * (reachTicks - 7), tick);
    }
    // the knob, with a glow and a soft shadow
    final knob = radius * 0.34;
    final reach = radius - knob - 4;
    final at = center + Offset(value.dx * reach, -value.dy * reach);
    if (active) {
      canvas.drawCircle(
        at,
        knob * 1.7,
        Paint()
          ..color = Palette.remote.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }
    canvas.drawCircle(
      at.translate(0, 3),
      knob,
      Paint()
        ..color = active ? const Color(0x66000000) : const Color(0x26000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      at,
      knob,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: active
              ? [const Color(0xE6FFC283), Palette.remote.withValues(alpha: 0.85)]
              : const [Color(0x73FFFFFF), Color(0x40BFC7CB)],
        ).createShader(Rect.fromCircle(center: at, radius: knob)),
    );
    // an edge, so the see-through knob still reads on a bright picture
    canvas.drawCircle(
      at,
      knob,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = active ? const Color(0x00000000) : const Color(0x80FFFFFF),
    );
    canvas.drawCircle(
      at,
      knob * 0.42,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0x33000000),
    );
  }

  @override
  bool shouldRepaint(_StickPainter oldDelegate) => oldDelegate.value != value;
}
