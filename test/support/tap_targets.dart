import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android's 48 x 48 dp tap targets, measured as flutter_test's [androidTapTargetGuideline]
/// measures them (the semantics node of everything tapped or long-pressed, as clipped on the
/// screen; one touching the screen's edge is left out), with two differences:
///
/// * a target cut by the edge of a list it scrolls in is left out, as flutter_test means to,
///   but with both rects on the screen (flutter_test compares a target's rect in its list's
///   parent with the list's own, so it misses a list item cut at the list's end);
/// * what [allowed] finds is left out: a target known to be smaller on that screen, with a test
///   of its own for the size it keeps.
class TapTargets extends AccessibilityGuideline {
  const TapTargets({this.allowed});

  /// Widgets whose targets are smaller on purpose; null for none.
  final Finder? allowed;

  static const size = Size(48, 48);

  /// How close to an edge a target is still cut by it, in physical pixels.
  static const _touch = 0.5;

  @override
  String get description => 'Tappable objects should be at least $size';

  @override
  FutureOr<Evaluation> evaluate(WidgetTester tester) {
    final view = tester.view;
    final ratio = view.devicePixelRatio;
    final allowed = [
      if (this.allowed case final finder?)
        for (var i = 0; i < finder.evaluate().length; i++)
          _scale(tester.getRect(finder.at(i)), ratio).inflate(1),
    ];
    var result = const Evaluation.pass();
    for (final renderView in tester.binding.renderViews) {
      final root = renderView.owner!.semanticsOwner!.rootSemanticsNode!;
      final screen = Offset.zero & renderView.flutterView.physicalSize;
      void visit(SemanticsNode node) {
        node.visitChildren((child) {
          visit(child);
          return true;
        });
        final failure = _check(node, screen, allowed, ratio);
        if (failure != null) result += Evaluation.fail(failure);
      }

      visit(root);
    }
    return result;
  }

  /// Why [node] is too small, or null.
  String? _check(SemanticsNode node, Rect screen, List<Rect> allowed, double ratio) {
    if (node.isMergedIntoParent) return null;
    final data = node.getSemanticsData();
    final tapped =
        data.hasAction(ui.SemanticsAction.tap) || data.hasAction(ui.SemanticsAction.longPress);
    if (!tapped || data.flagsCollection.isHidden || data.flagsCollection.isLink) return null;
    final rect = _onScreen(node);
    if (_touches(rect, screen)) return null;
    for (var list = node.parent; list != null; list = list.parent) {
      if (list.flagsCollection.hasImplicitScrolling && _touches(rect, _onScreen(list))) {
        return null;
      }
    }
    if (allowed.any((area) => area.contains(rect.topLeft) && area.contains(rect.bottomRight))) {
      return null;
    }
    final found = rect.size / ratio;
    if (found.width >= size.width - precisionErrorTolerance &&
        found.height >= size.height - precisionErrorTolerance) {
      return null;
    }
    return '${data.label.isEmpty ? data.tooltip : data.label} at ${_scale(rect, 1 / ratio)}: '
        '${found.width.toStringAsFixed(1)} x ${found.height.toStringAsFixed(1)}, '
        'less than $size';
  }

  /// [node]'s rect on the screen, in physical pixels.
  static Rect _onScreen(SemanticsNode node) {
    var rect = node.rect;
    for (SemanticsNode? current = node; current != null; current = current.parent) {
      final transform = current.transform;
      if (transform != null) rect = MatrixUtils.transformRect(transform, rect);
    }
    return rect;
  }

  static bool _touches(Rect child, Rect parent) =>
      child.left - parent.left <= _touch ||
      parent.right - child.right <= _touch ||
      child.top - parent.top <= _touch ||
      parent.bottom - child.bottom <= _touch;

  static Rect _scale(Rect rect, double by) =>
      Rect.fromLTRB(rect.left * by, rect.top * by, rect.right * by, rect.bottom * by);
}
