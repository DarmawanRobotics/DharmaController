import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';
import '../drive_layout.dart';
import 'view_buttons.dart';

/// Under the map's buttons: the layers of the map the robot offers ([DriveController.layerToggles]),
/// each switched on or off for this robot: Peta (the map of its registered clouds), LiDAR (the
/// live scan) and Field (the protective field). A layer switched on that the robot says waits or
/// is unavailable gets a small note under them ([DriveController.layerNote]), never an error.
/// Beside the Field toggle, on a robot that takes `field_size`, a small control opens the panel
/// of the field's size ([DriveController.offersFieldSize]).
class LayerToggles extends StatelessWidget {
  const LayerToggles({super.key, required this.c, required this.width});

  final DriveController c;

  /// The toggles' width: the small view's. The note may run wider, as far as the room it is given.
  final double width;

  Services get s => c.s;

  /// The room under the view buttons the toggles take beside a small view [width] wide: their
  /// row and the line of a note, kept whether a note shows or not, so that nothing beside them
  /// moves when one comes.
  static double heightFor(double width) => ViewButtons.heightFor(width) + noteGap + noteHeight;

  static const noteGap = 4.0;
  static const noteHeight = 20.0;

  /// The room between two toggles, and between the Field toggle and the control beside it.
  static const gap = 5.0;

  /// How much wider than the small view [width] the toggles are: the control of the field's size
  /// beside them (a square as tall as they are), on a robot that offers it.
  static double extraWidth(DriveController c, double width) =>
      c.offersFieldSize ? gap + ViewButtons.heightFor(width) : 0;

  /// Everything the toggles show, as plain values: built again only when it changes.
  static Object? pick(DriveController c) => (
    c.layerToggles.join(' '),
    [for (final layer in c.layerToggles) c.layerOn(layer)].join(' '),
    c.layerNote,
    c.offersFieldSize,
    c.fieldSize.open,
  );

  static const _icons = {
    Layers.map: Icons.map_rounded,
    Layers.lidar: Icons.radar_rounded,
    Layers.field: Icons.shield_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final layers = c.layerToggles;
    if (layers.isEmpty) return const SizedBox.shrink();
    final note = c.layerNote;
    final height = ViewButtons.heightFor(width);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: width,
              child: Row(
                children: [
                  for (var i = 0; i < layers.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Expanded(child: _toggle(layers[i], height)),
                  ],
                ],
              ),
            ),
            if (c.offersFieldSize) ...[const SizedBox(width: gap), _fieldSize(height)],
          ],
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: noteGap),
            child: _note(note),
          ),
      ],
    );
  }

  Widget _toggle(String layer, double height) {
    final on = c.layerOn(layer);
    final label = s.t('layer_$layer');
    return Semantics(
      toggled: on,
      child: Tooltip(
        message: label,
        child: Material(
          key: ValueKey('layer-$layer'),
          color: on ? Palette.auto.withValues(alpha: 0.28) : glassColor(s.settings.panelOpacity),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Shape.control),
            side: BorderSide(color: on ? Palette.auto : Palette.tint.withAlpha(0x1A)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Shape.control),
            onTap: () => c.toggleLayer(layer),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                // a narrow view (a Retroid's) makes the words smaller, never cut
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_icons[layer], size: 18, color: on ? Palette.auto : Palette.muted),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: Txt.label.copyWith(color: on ? Palette.text : Palette.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The control beside the Field toggle: opens the panel of the field's size, lit while it is
  /// open; a tap again closes it.
  Widget _fieldSize(double height) {
    final open = c.fieldSize.open;
    return Semantics(
      toggled: open,
      child: Tooltip(
        message: s.t('field_size'),
        child: Material(
          key: const ValueKey('field-size-open'),
          color: open ? Palette.auto.withValues(alpha: 0.28) : glassColor(s.settings.panelOpacity),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Shape.control),
            side: BorderSide(color: open ? Palette.auto : Palette.tint.withAlpha(0x1A)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Shape.control),
            onTap: c.toggleFieldSize,
            child: SizedBox.square(
              dimension: height,
              child: Icon(Icons.tune_rounded, size: 20, color: open ? Palette.auto : Palette.text),
            ),
          ),
        ),
      ),
    );
  }

  /// One quiet line: what waits, and why. Cut short where it does not fit; whole when held.
  Widget _note(String text) {
    return Tooltip(
      message: text,
      child: Container(
        key: const ValueKey('layer-note'),
        height: noteHeight,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: glassBox(s.settings.panelOpacity, Shape.chip),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hourglass_top_rounded, size: 13, color: Palette.muted),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: Txt.small.copyWith(fontSize: 12, height: 1.1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
