import 'package:flutter/widgets.dart';

/// Builds and paints everything under [root] again, for when the palette in use changed.
///
/// Widgets read their colours as they build and paint. A constant widget is not built again
/// by itself, and a painter whose data did not change is not painted again.
void redraw(Element root) {
  void visit(Element element) {
    element.markNeedsBuild();
    if (element is RenderObjectElement) element.renderObject.markNeedsPaint();
    element.visitChildren(visit);
  }

  root.visitChildren(visit);
}
