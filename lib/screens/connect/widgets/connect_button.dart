import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// The one button: connect, or cancel with a light sweeping through it while connecting. A glove
/// high, its words onRemote on REMOTE's orange (white there is 3.68:1 in the light look).
class ConnectButton extends StatefulWidget {
  const ConnectButton({
    super.key,
    required this.connecting,
    required this.label,
    required this.onPressed,
  });

  final bool connecting;
  final String label;
  final VoidCallback onPressed;

  @override
  State<ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<ConnectButton> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didUpdateWidget(ConnectButton old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() {
    if (widget.connecting && !_sweep.isAnimating) _sweep.repeat();
    if (!widget.connecting && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connecting = widget.connecting;
    final ink = connecting ? Palette.text : Palette.onRemote;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Shape.control),
        boxShadow: connecting
            ? const []
            : [
                // the key's lower edge
                BoxShadow(
                  color: Color.lerp(Palette.remote, const Color(0xFF000000), 0.4)!,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Material(
        color: connecting ? Palette.tint.withAlpha(0x14) : Palette.remote,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Shape.control),
          side: BorderSide(color: connecting ? Palette.edge : Colors.transparent),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onPressed,
          child: Stack(
            children: [
              if (connecting)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _sweep,
                    builder: (context, _) => FractionallySizedBox(
                      alignment: Alignment(-1 + 2 * _sweep.value, 0),
                      widthFactor: 0.4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Palette.auto.withAlpha(0),
                              Palette.auto.withAlpha(0x40),
                              Palette.auto.withAlpha(0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Hit.glove),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(26, Gap.s, 22, Gap.s),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (connecting) ...[
                        SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: ink),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Text(
                        widget.label,
                        style: Txt.label.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: ink,
                        ),
                      ),
                      if (!connecting) ...[
                        const SizedBox(width: 10),
                        Icon(Icons.arrow_forward_rounded, size: 20, color: ink),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
