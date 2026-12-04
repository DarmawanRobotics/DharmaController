import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';

/// Dark floor grid shown when there is no video.
class CameraBackdrop extends StatelessWidget {
  const CameraBackdrop({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GridPainter(),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.videocam_off_rounded, color: Palette.muted, size: 28),
            const SizedBox(height: 8),
            Text(text, style: Txt.small),
          ],
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.night);
    final line = Paint()
      ..color = Palette.tint.withAlpha(0x12)
      ..strokeWidth = 1;
    const step = 48.0;
    for (var x = size.width / 2 % step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = size.height / 2 % step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}
