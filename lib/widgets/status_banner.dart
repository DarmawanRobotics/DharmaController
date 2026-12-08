import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// How a [StatusBanner] reads: what the robot does, a warning, a danger, done.
enum BannerTone { info, caution, danger, ok }

/// The button at a [StatusBanner]'s end.
class BannerAction {
  const BannerAction(this.label, this.onPressed, {this.key});

  final String label;

  /// Null while the action it asked for is under way.
  final VoidCallback? onPressed;
  final Key? key;
}

/// A notice over the picture in a solid fill, so it reads on any picture and in the sun: its
/// icon and one line of words, a smaller [detail] under them when given, and a button to act on
/// it. The button is the banner turned inside out: its face in the colour of the banner's words,
/// its label in the banner's colour (white on a red banner, with red words).
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.tone,
    required this.icon,
    required this.text,
    this.detail,
    this.action,
  });

  final BannerTone tone;
  final IconData icon;

  /// One line; cut with an ellipsis when the banner is too narrow.
  final String text;

  /// Under [text], whole on two lines at most: what holds the robot, what to do.
  final String? detail;
  final BannerAction? action;

  /// The fill of [tone] and the colour of the words on it, 4.5:1 and more in both looks.
  static (Color fill, Color ink) colors(BannerTone tone) => switch (tone) {
    BannerTone.danger => (Palette.stopStrong, Colors.white),
    BannerTone.caution => (Palette.caution, Palette.onCaution),
    BannerTone.ok => (Palette.ok, Palette.ink),
    BannerTone.info => (Palette.auto, Palette.ink),
  };

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = colors(tone);
    final action = this.action;
    final detail = this.detail;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: EdgeInsets.fromLTRB(Gap.m, 2, action == null ? Gap.l : 2, 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(Shape.control),
        boxShadow: const [
          BoxShadow(color: Color(0x59000000), blurRadius: 12, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: ink),
          const SizedBox(width: Gap.s),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.xs),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.label.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: ink,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail,
                      key: const ValueKey('banner-detail'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.small.copyWith(fontWeight: FontWeight.w600, color: ink),
                    ),
                ],
              ),
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: Gap.m),
            TextButton(
              key: action.key,
              style: TextButton.styleFrom(
                backgroundColor: ink,
                foregroundColor: fill,
                disabledBackgroundColor: ink.withValues(alpha: 0.6),
                disabledForegroundColor: fill.withValues(alpha: 0.8),
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: Gap.l),
              ),
              onPressed: action.onPressed,
              child: Text(action.label),
            ),
          ],
        ],
      ),
    );
  }
}
