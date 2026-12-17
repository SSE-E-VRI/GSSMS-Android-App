import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show InputDecorator;

/// After the next frame, scrolls the first [InputDecorator] under [root] that
/// shows an error into view. Call it when a form submit fails validation.
void scrollToFirstError(BuildContext? root) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (root == null || !root.mounted) return;
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is InputDecorator && widget.decoration.errorText != null) {
        found = element;
        return;
      }
      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    final target = found;
    if (target != null) {
      Scrollable.ensureVisible(target,
          alignment: 0.2, duration: const Duration(milliseconds: 250));
    }
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}
