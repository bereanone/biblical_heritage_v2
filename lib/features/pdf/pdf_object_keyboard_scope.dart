import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pdf_reader_layout.dart';

/// Handles object deletion only after a page/sidebar object takes focus.
/// Text fields and modal dialogs keep their own character-deletion behavior.
class PdfObjectKeyboardScope extends StatelessWidget {
  const PdfObjectKeyboardScope({
    super.key,
    required this.focusNode,
    this.autofocus = false,
    required this.enabled,
    required this.onDelete,
    this.onScrollScreen,
    this.onScrollHorizontal,
    required this.child,
  });
  final FocusNode focusNode;
  final bool autofocus;
  final bool enabled;
  final VoidCallback onDelete;
  final ValueChanged<bool>? onScrollScreen, onScrollHorizontal;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    autofocus: autofocus,
    onKeyEvent: (node, event) {
      if (!enabled ||
          !node.hasPrimaryFocus ||
          ModalRoute.of(context)?.isCurrent == false ||
          event is! KeyDownEvent ||
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isAltPressed) {
        return KeyEventResult.ignored;
      }
      final right = pdfHorizontalScrollDirection(event.logicalKey);
      if (right != null && onScrollHorizontal != null) {
        onScrollHorizontal!(right);
        return KeyEventResult.handled;
      }
      final down = pdfScreenScrollDirection(event.logicalKey);
      if (down != null && onScrollScreen != null) {
        onScrollScreen!(down);
        return KeyEventResult.handled;
      }
      if (event.logicalKey != LogicalKeyboardKey.delete &&
          event.logicalKey != LogicalKeyboardKey.backspace) {
        return KeyEventResult.ignored;
      }
      onDelete();
      return KeyEventResult.handled;
    },
    child: child,
  );
}
