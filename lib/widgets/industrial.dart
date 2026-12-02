/// The parts of the driving screen's industrial look: solid bars with instrument-style cells,
/// square tiles, segmented switches, titled panels and the e-stop.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// A titled panel over the video: a small-capitals header, a hairline, then its content.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(10, 7, 10, 8),
    this.onTap,
    this.onLongPress,
    this.accent,
  });

  final Widget child;
  final String? title;
  final Widget? trailing;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// A thin bar of this colour on the left edge (a state at a glance).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      decoration: BoxDecoration(
        color: Palette.plate,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (accent != null) Container(width: 3, color: accent),
            Expanded(
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null) ...[
                      Row(
                        children: [
                          Expanded(child: Text(title!.toUpperCase(), style: Txt.micro)),
                          if (trailing != null) trailing!,
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    child,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null && onLongPress == null) return body;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: body,
    );
  }
}

/// One cell of the status bar: a small-capitals label over its value.
class StatusCell extends StatelessWidget {
  const StatusCell({super.key, required this.label, required this.value, this.onTap});

  final String label;
  final Widget value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cell = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: Txt.micro.copyWith(fontSize: 8.5)),
          const SizedBox(height: 3),
          value,
        ],
      ),
    );
    if (onTap == null) return cell;
    return InkWell(onTap: onTap, child: cell);
  }
}

/// An icon and a value in one line, for a [StatusCell].
class CellValue extends StatelessWidget {
  const CellValue({super.key, required this.text, this.icon, this.color = Palette.text, this.lead});

  final String text;
  final IconData? icon;
  final Color color;

  /// Drawn before the text instead of [icon] (signal bars, a status light).
  final Widget? lead;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (lead != null) ...[lead!, const SizedBox(width: 5)],
        if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.figure.copyWith(fontSize: 12.5, color: color),
          ),
        ),
      ],
    );
  }
}

/// A small round light: green, amber, red.
class StatusLight extends StatelessWidget {
  const StatusLight({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 5)],
      ),
    );
  }
}

/// A hairline between the cells of a bar.
class BarDivider extends StatelessWidget {
  const BarDivider({super.key, this.vertical = true});

  final bool vertical;

  @override
  Widget build(BuildContext context) => vertical
      ? Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: Palette.line)
      : Container(height: 1, color: Palette.line);
}

/// A button of a bar (disconnect, settings): a raised square, clearly something to press.
class BarButton extends StatelessWidget {
  const BarButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 34,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Palette.raised,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: 19, color: onPressed == null ? Palette.line : Palette.text),
            ),
          ),
        ),
      ),
    );
  }
}

/// A square tile with an icon over a short label: the robot's actions, the tools.
class Tile extends StatelessWidget {
  const Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tint = Palette.text,
    this.active = false,
    this.busy = false,
    this.width = 64,
    this.height = 46,
    this.framed = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color tint;

  /// Lit: recording, patrolling, the mode it is in.
  final bool active;
  final bool busy;
  final double width;
  final double height;

  /// A raised box with an edge; off for the tools of the bottom bar.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = enabled ? tint : Palette.muted.withValues(alpha: 0.45);
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: active
            ? tint.withValues(alpha: 0.16)
            : (framed ? Palette.raised : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: active
                ? tint.withValues(alpha: 0.8)
                : (framed ? Palette.edge : Colors.transparent),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: busy || !enabled
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
          child: SizedBox(
            width: width,
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: height < 40 ? 16 : 20,
                  child: Center(
                    child: busy
                        ? SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.8, color: tint),
                          )
                        : Icon(icon, size: height < 40 ? 16 : 19, color: color),
                  ),
                ),
                SizedBox(height: height < 40 ? 2 : 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Txt.micro.copyWith(
                      fontSize: 8.5,
                      letterSpacing: 0.6,
                      color: enabled ? Palette.text : Palette.muted.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice of a [Segments] switch.
class Segment<T> {
  const Segment(this.value, this.label, {this.color = Palette.text, this.icon});

  final T value;
  final String label;

  /// The fill when selected.
  final Color color;
  final IconData? icon;
}

/// A segmented switch with square ends: AUTO / REMOTE, the speed level, the camera.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelect,
    this.height = 36,
    this.minWidth = 44,
    this.busy = false,
    this.fontSize = 12,
    this.padding = 10,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T>? onSelect;
  final double height;
  final double minWidth;
  final bool busy;
  final double fontSize;

  /// Room left and right of each label.
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Palette.night,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Palette.edge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (final segment in segments) _segment(segment, segment.value == selected)],
      ),
    );
  }

  Widget _segment(Segment<T> segment, bool on) {
    final dark = segment.color.computeLuminance() > 0.4;
    final ink = on ? (dark ? Palette.night : Colors.white) : Palette.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: on || onSelect == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onSelect!(segment.value);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: BoxConstraints(minWidth: minWidth),
        padding: EdgeInsets.symmetric(horizontal: padding),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? segment.color : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (segment.icon != null) ...[
              Icon(segment.icon, size: 15, color: ink),
              const SizedBox(width: 5),
            ],
            Text(
              segment.label.toUpperCase(),
              style: Txt.label.copyWith(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: ink,
              ),
            ),
            if (on && busy) ...[
              const SizedBox(width: 6),
              SizedBox.square(
                dimension: 10,
                child: CircularProgressIndicator(strokeWidth: 1.5, color: ink),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The software e-stop as an industrial mushroom button: red on a yellow collar.
class EStopButton extends StatelessWidget {
  const EStopButton({super.key, required this.onPressed, required this.engaged, this.size = 58});

  final VoidCallback onPressed;
  final bool engaged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Emergency stop',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.heavyImpact();
          onPressed();
        },
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.08),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Palette.caution,
            boxShadow: [
              BoxShadow(
                color: Palette.stop.withValues(alpha: engaged ? 0.75 : 0.25),
                blurRadius: engaged ? 16 : 6,
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.4),
                colors: [const Color(0xFFFF6B6B), Palette.stop, const Color(0xFFB3191C)],
                stops: const [0, 0.55, 1],
              ),
              border: Border.all(color: const Color(0x66000000), width: 1.5),
            ),
            alignment: Alignment.center,
            child: Text(
              'STOP',
              style: TextStyle(
                fontFamily: Txt.family,
                fontSize: size * 0.24,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Something the robot reports, shown over the picture: a dark pill without an edge (it is not
/// a button; one that opens a page ends in a chevron).
class InfoBadge extends StatelessWidget {
  const InfoBadge({
    super.key,
    required this.icon,
    required this.text,
    this.color = Palette.text,
    this.onTap,
  });

  final IconData icon;
  final String text;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 9, 4),
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(text, style: Txt.label.copyWith(fontSize: 12, color: color)),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 15, color: color.withValues(alpha: 0.7)),
          ],
        ],
      ),
    );
    if (onTap == null) return badge;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: badge);
  }
}

/// AUTO / REMOTE as one button in the colour of who drives: a tap hands over to the other.
class ModeButton extends StatelessWidget {
  const ModeButton({
    super.key,
    required this.remote,
    required this.label,
    required this.hint,
    required this.onPressed,
    this.busy = false,
  });

  final bool remote;

  /// AUTO or REMOTE, and what a tap does ("tap: REMOTE").
  final String label;
  final String hint;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final color = remote ? Palette.remote : Palette.auto;
    final ink = Palette.night;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: onPressed == null ? color.withValues(alpha: 0.4) : color,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: busy || onPressed == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  onPressed!();
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 14, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 22,
                  child: busy
                      ? Padding(
                          padding: const EdgeInsets.all(3),
                          child: CircularProgressIndicator(strokeWidth: 2, color: ink),
                        )
                      : Icon(
                          remote ? Icons.sports_esports_rounded : Icons.smart_toy_rounded,
                          size: 22,
                          color: ink,
                        ),
                ),
                const SizedBox(width: 9),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: Txt.label.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      hint,
                      style: Txt.micro.copyWith(fontSize: 8.5, color: ink.withValues(alpha: 0.7)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The speed level as one button: three bars, the lit ones are the level; a tap goes up and
/// wraps round to 1.
class SpeedButton extends StatelessWidget {
  const SpeedButton({super.key, required this.level, required this.label, required this.onPressed});

  final int level;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = switch (level) {
      1 => Palette.ok,
      2 => Palette.caution,
      _ => Palette.remote,
    };
    return Semantics(
      button: true,
      label: '$label $level',
      child: Material(
        color: Palette.raised,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.selectionClick();
            onPressed();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 1; i <= 3; i++)
                      Container(
                        width: 5,
                        height: 8.0 + i * 5,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(
                          color: i <= level ? color : Palette.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 6),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(), style: Txt.micro.copyWith(fontSize: 8.5)),
                    const SizedBox(height: 2),
                    Text(
                      '$level',
                      style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
