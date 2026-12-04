import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// The start screen's ground: a drawing sheet with a fine grid, every fifth line firmer.
class ConnectBackdrop extends CustomPainter {
  const ConnectBackdrop();

  static const _step = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.night);
    final fine = Paint()
      ..color = Palette.tint.withAlpha(0x0A)
      ..strokeWidth = 1;
    final firm = Paint()
      ..color = Palette.tint.withAlpha(0x14)
      ..strokeWidth = 1;
    for (var i = 0; i * _step <= size.width; i++) {
      final x = i * _step;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 5 == 0 ? firm : fine);
    }
    for (var i = 0; i * _step <= size.height; i++) {
      final y = i * _step;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 5 == 0 ? firm : fine);
    }
  }

  @override
  bool shouldRepaint(ConnectBackdrop oldDelegate) => false;
}
