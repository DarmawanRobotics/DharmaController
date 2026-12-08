import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A row as wide as its children that, when they do not all fit, drops whole children, the
/// least important first, instead of shrinking every one of them: a status bar on a narrow
/// screen loses its last cells, its words keep their size. A hairline in [divider] stands
/// between two children it shows; the children are as tall as the row.
class PriorityRow extends MultiChildRenderObjectWidget {
  const PriorityRow({
    super.key,
    required this.priorities,
    required this.divider,
    this.dividerHeight = 24,
    super.children,
  });

  /// How much each child matters, in the children's order: the lowest goes first, and of two
  /// alike the later one. A child without one counts 0.
  final List<int> priorities;
  final Color divider;
  final double dividerHeight;

  @override
  RenderPriorityRow createRenderObject(BuildContext context) =>
      RenderPriorityRow(priorities: priorities, divider: divider, dividerHeight: dividerHeight);

  @override
  void updateRenderObject(BuildContext context, RenderPriorityRow renderObject) {
    renderObject
      ..priorities = priorities
      ..divider = divider
      ..dividerHeight = dividerHeight;
  }
}

class _RowData extends ContainerBoxParentData<RenderBox> {
  /// Kept: laid out, painted, hit and read out.
  bool shown = true;
}

/// The render object of a [PriorityRow].
class RenderPriorityRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowData> {
  RenderPriorityRow({
    required this._priorities,
    required this._divider,
    required this._dividerHeight,
  });

  /// The hairline's width.
  static const _line = 1.0;

  List<int> _priorities;
  set priorities(List<int> value) {
    if (listEquals(value, _priorities)) return;
    _priorities = value;
    markNeedsLayout();
  }

  Color _divider;
  set divider(Color value) {
    if (value == _divider) return;
    _divider = value;
    markNeedsPaint();
  }

  double _dividerHeight;
  set dividerHeight(double value) {
    if (value == _dividerHeight) return;
    _dividerHeight = value;
    markNeedsPaint();
  }

  /// Which children are shown now, in their order (for tests).
  @visibleForTesting
  List<bool> get shown => [
    for (var child = firstChild; child != null; child = childAfter(child))
      (child.parentData! as _RowData).shown,
  ];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowData) child.parentData = _RowData();
  }

  int _priority(int i) => i < _priorities.length ? _priorities[i] : 0;

  /// The children in the row's [constraints]: as tall as it allows, as wide as each needs.
  BoxConstraints _inner(BoxConstraints constraints) => BoxConstraints(
    maxWidth: constraints.maxWidth,
    minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
    maxHeight: constraints.maxHeight,
  );

  /// Which children fit in [maxWidth] beside each other, given their [widths].
  List<bool> _fit(List<double> widths, double maxWidth) {
    final shown = List.filled(widths.length, true);
    double total() {
      var sum = 0.0, n = 0;
      for (var i = 0; i < widths.length; i++) {
        if (!shown[i]) continue;
        sum += widths[i];
        n++;
      }
      return sum + _line * math.max(0, n - 1);
    }

    // the most important one stays, even alone too wide
    while (total() > maxWidth + precisionErrorTolerance && shown.where((s) => s).length > 1) {
      var drop = -1;
      for (var i = 0; i < widths.length; i++) {
        if (shown[i] && (drop < 0 || _priority(i) <= _priority(drop))) drop = i;
      }
      shown[drop] = false;
    }
    return shown;
  }

  Size _arrange(BoxConstraints constraints, {required bool dry}) {
    final inner = _inner(constraints);
    final children = <RenderBox>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      children.add(child);
    }
    final sizes = [
      for (final child in children)
        dry ? child.getDryLayout(inner) : (child..layout(inner, parentUsesSize: true)).size,
    ];
    final shown = _fit([for (final size in sizes) size.width], constraints.maxWidth);
    var x = 0.0, height = 0.0;
    var changed = false;
    for (var i = 0; i < children.length; i++) {
      final data = children[i].parentData! as _RowData;
      if (!dry && data.shown != shown[i]) {
        data.shown = shown[i];
        changed = true;
      }
      if (!shown[i]) continue;
      if (x > 0) x += _line;
      if (!dry) data.offset = Offset(x, 0);
      x += sizes[i].width;
      height = math.max(height, sizes[i].height);
    }
    final size = constraints.constrain(Size(x, height));
    // another set of children is read out
    if (changed) markNeedsSemanticsUpdate();
    if (!dry) {
      // each one in the middle of the row's height
      for (var i = 0; i < children.length; i++) {
        final data = children[i].parentData! as _RowData;
        if (shown[i]) data.offset = Offset(data.offset.dx, (size.height - sizes[i].height) / 2);
      }
    }
    return size;
  }

  @override
  void performLayout() => size = _arrange(constraints, dry: false);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) => _arrange(constraints, dry: true);

  @override
  double computeMinIntrinsicWidth(double height) {
    // the most important child alone
    var best = -1, i = 0;
    var width = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child), i++) {
      if (best < 0 || _priority(i) > _priority(best)) {
        best = i;
        width = child.getMaxIntrinsicWidth(height);
      }
    }
    return width;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var sum = 0.0, n = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      sum += child.getMaxIntrinsicWidth(height);
      n++;
    }
    return sum + _line * math.max(0, n - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) => _tallest((c) => c.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _tallest((c) => c.getMaxIntrinsicHeight(width));

  double _tallest(double Function(RenderBox child) of) {
    var height = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      height = math.max(height, of(child));
    }
    return height;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final line = Paint()..color = _divider;
    var first = true;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _RowData;
      if (!data.shown) continue;
      if (!first) {
        final top = offset.dy + (size.height - _dividerHeight) / 2;
        context.canvas.drawRect(
          Rect.fromLTWH(offset.dx + data.offset.dx - _line, top, _line, _dividerHeight),
          line,
        );
      }
      first = false;
      context.paintChild(child, data.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final data = child.parentData! as _RowData;
      if (!data.shown) continue;
      final box = child;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) => box.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if ((child.parentData! as _RowData).shown) visitor(child);
    }
  }
}
