import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// A page opened over the drive screen (sites and routes, the patrol): a header a glove high
/// with the way back (48), the [title] and the page's [actions] on its right, then the [body]
/// with [Gap.l] at its sides and foot.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.back,
    required this.body,
    this.actions = const [],
  });

  final String title;

  /// What the back button is called (its tooltip, and what a screen reader says).
  final String back;
  final Widget body;

  /// On the header's right, in its height: icon buttons, a text button.
  final List<Widget> actions;

  /// The header's height.
  static const headerHeight = Hit.glove;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('page-header'),
              height: headerHeight,
              child: Row(
                children: [
                  const SizedBox(width: Gap.xs),
                  IconButton(
                    key: const ValueKey('page-back'),
                    tooltip: back,
                    style: IconButton.styleFrom(minimumSize: const Size.square(Hit.min)),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: Gap.xs),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.title.copyWith(fontSize: 20),
                    ),
                  ),
                  ...actions,
                  const SizedBox(width: Gap.s),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.l),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
