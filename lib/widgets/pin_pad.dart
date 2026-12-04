import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Asks for the admin PIN on a number pad; true when the right one was entered.
Future<bool> askPin(
  BuildContext context, {
  required String pin,
  required String title,
  required String wrong,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0xCC000000),
    builder: (context) => _PinDialog(pin: pin, title: title, wrong: wrong),
  );
  return ok ?? false;
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.pin, required this.title, required this.wrong});

  final String pin;
  final String title;
  final String wrong;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> with SingleTickerProviderStateMixin {
  String _entered = '';
  bool _failed = false;
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _press(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      _failed = false;
      if (key == '<') {
        if (_entered.isNotEmpty) _entered = _entered.substring(0, _entered.length - 1);
      } else if (_entered.length < widget.pin.length) {
        _entered += key;
      }
    });
    if (_entered.length == widget.pin.length) _check();
  }

  void _check() {
    if (_entered == widget.pin) {
      Navigator.of(context).pop(true);
      return;
    }
    HapticFeedback.heavyImpact();
    _shake.forward(from: 0);
    setState(() {
      _failed = true;
      _entered = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final digits = widget.pin.length;
    return Dialog(
      backgroundColor: Palette.panel,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.panel),
        side: BorderSide(color: Palette.edge),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 170,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_rounded, color: Palette.auto, size: 22),
                  const SizedBox(height: 10),
                  Text(widget.title, style: Txt.title),
                  const SizedBox(height: 14),
                  AnimatedBuilder(
                    animation: _shake,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(
                        math.sin(_shake.value * math.pi * 6) * 8 * (1 - _shake.value),
                        0,
                      ),
                      child: child,
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < digits; i++)
                          Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _entered.length ? Palette.text : Colors.transparent,
                              border: Border.all(
                                color: _failed ? Palette.stop : Palette.muted,
                                width: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 16,
                    child: _failed
                        ? Text(widget.wrong, style: Txt.small.copyWith(color: Palette.stop))
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: 3 * 58 + 2 * 8,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final key in const [
                    '1',
                    '2',
                    '3',
                    '4',
                    '5',
                    '6',
                    '7',
                    '8',
                    '9',
                    'x',
                    '0',
                    '<',
                  ])
                    _key(key),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _key(String key) {
    final Widget face = switch (key) {
      '<' => Icon(Icons.backspace_outlined, size: 20, color: Palette.muted),
      'x' => Icon(Icons.close_rounded, size: 20, color: Palette.muted),
      _ => Text(key, style: Txt.title.copyWith(fontSize: 20)),
    };
    return SizedBox(
      width: 58,
      height: 44,
      child: Material(
        color: key == 'x' || key == '<' ? Colors.transparent : Palette.raised,
        borderRadius: BorderRadius.circular(Shape.control),
        child: InkWell(
          borderRadius: BorderRadius.circular(Shape.control),
          onTap: () => key == 'x' ? Navigator.of(context).pop(false) : _press(key),
          child: Center(child: face),
        ),
      ),
    );
  }
}
