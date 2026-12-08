import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:pdfrx/pdfrx.dart';

/// Ordinary dragging pans; the viewer's long press starts text selection.
/// Pointer events extend that selection while the same press remains held.
class PdfPressDragSelection {
  PdfPressDragSelection(this.controller, {this.onSelectionTap});

  final Future<void> Function(Offset position)? onSelectionTap;
  bool _pressedSelection = false;

  final PdfViewerController controller;
  PdfTextSelectionPoint? _anchor;
  Offset? _latestPosition;
  bool _held = false, _dragged = false, _longPressed = false;
  Offset _pointerStart = Offset.zero;
  int? _protectedPointer;

  void protectPointer(PointerDownEvent event) =>
      _protectedPointer = event.pointer;
  int _gesture = 0, _move = 0;

  void _trySelect(Future<void> operation) {
    unawaited(
      operation.catchError((Object _) {
        /* Missing PDF text cannot block reading. */
      }),
    );
  }

  void pointerDown(PointerDownEvent event) {
    final protected = _protectedPointer;
    final inside = containsSelection(event.position);
    cancel();
    _pressedSelection = inside;
    _protectedPointer = protected;
    _held = event.buttons == kPrimaryButton;
    _pointerStart = event.position;
  }

  void cancel() {
    _gesture++;
    _move++;
    _held = false;
    _pressedSelection = false;
    _dragged = false;
    _longPressed = false;
    _anchor = null;
    _latestPosition = null;
    _protectedPointer = null;
  }

  bool onGeneralTap(
    BuildContext context,
    PdfViewerController viewer,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    if (details.type == PdfViewerGeneralTapType.tap && _pressedSelection) {
      return true;
    }
    if (details.type != PdfViewerGeneralTapType.longPress) return false;
    _longPressed = true;
    if (details.tapOn == PdfViewerPart.background) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'No selectable text at this spot. Text in an image needs OCR.',
          ),
        ),
      );
      return true;
    }
    _trySelect(_begin(details.documentPosition));
    return true;
  }

  void beginAtGlobal(Offset position) {
    _longPressed = true;
    if (!controller.isReady) return;
    final point = controller.globalToDocument(position);
    if (point != null) _trySelect(_begin(point));
  }

  Future<void> _begin(Offset point) async {
    if (!_held ||
        !controller.isReady ||
        !controller.textSelectionDelegate.isCopyAllowed) {
      return;
    }
    final gesture = _gesture;
    final selection = controller.textSelectionDelegate;
    await selection.selectWord(point);
    if (!_held || gesture != _gesture) return;
    _anchor = selection.textSelectionPointRange?.start;
    if (_latestPosition case final position?) _trySelect(_extend(position));
  }

  void pointerMove(PointerMoveEvent event) {
    if (!_held) return;
    _dragged = _dragged || (event.position - _pointerStart).distance > 8;
    _latestPosition = event.position;
    if (_anchor != null) _trySelect(_extend(event.position));
  }

  void pointerUp(PointerUpEvent event) {
    if (_held &&
        !_dragged &&
        !_longPressed &&
        _protectedPointer != event.pointer &&
        controller.isReady) {
      if (_pressedSelection && containsSelection(event.position)) {
        final menu = onSelectionTap;
        if (menu != null) _trySelect(menu(event.position));
      } else {
        _trySelect(controller.textSelectionDelegate.clearTextSelection());
      }
    }
    _protectedPointer = null;
    if (_anchor != null) _trySelect(_extend(event.position));
    _held = false;
    _anchor = null;
  }

  bool containsSelection(Offset global) {
    if (!controller.isReady) return false;
    final range = controller.textSelectionDelegate.textSelectionPointRange;
    final point = controller.globalToDocument(global);
    if (range == null || point == null) return false;
    final hit = controller.getPdfPageHitTestResult(
      point,
      useDocumentLayoutCoordinates: true,
    );
    return hit != null &&
        pdfPointInSelection(range, hit.page.pageNumber, hit.offset);
  }

  Future<void> _extend(Offset global) async {
    final anchor = _anchor;
    if (anchor == null || !controller.isReady) return;
    final point = controller.globalToDocument(global);
    if (point == null) return;
    final hit = controller.getPdfPageHitTestResult(
      point,
      useDocumentLayoutCoordinates: true,
    );
    if (hit == null) return;
    final gesture = _gesture, move = ++_move;
    final text = hit.page.pageNumber == anchor.text.pageNumber
        ? anchor.text
        : await hit.page.loadStructuredText();
    if (gesture != _gesture || move != _move || !controller.isReady) return;
    final end = pdfTextPointAt(text, hit.offset);
    if (end != null) {
      await controller.textSelectionDelegate.setTextSelectionPointRange(
        PdfTextSelectionRange.fromPoints(anchor, end),
      );
    }
  }
}

/// Use the same eight-point proximity as the viewer's native text hit test.
PdfTextSelectionPoint? pdfTextPointAt(PdfPageText text, PdfPoint point) {
  double distance = 64;
  int? index;
  for (var i = 0; i < text.charRects.length; i++) {
    final rect = text.charRects[i];
    if (rect.containsPoint(point)) return PdfTextSelectionPoint(text, i);
    final next = rect.distanceSquaredTo(point);
    if (next <= distance) {
      distance = next;
      index = i;
    }
  }
  return index == null ? null : PdfTextSelectionPoint(text, index);
}

/// Hit-test actual selected glyphs, preserving gaps between separate lines.
bool pdfPointInSelection(
  PdfTextSelectionRange range,
  int page,
  PdfPoint point,
) {
  if (page < range.start.text.pageNumber || page > range.end.text.pageNumber) {
    return false;
  }
  final text = page == range.start.text.pageNumber
      ? range.start.text
      : range.end.text;
  if (text.pageNumber != page) return true;
  final first = page == range.start.text.pageNumber ? range.start.index : 0;
  final last = page == range.end.text.pageNumber
      ? range.end.index
      : text.charRects.length - 1;
  for (var i = first; i <= last; i++) {
    if (i >= 0 &&
        i < text.charRects.length &&
        text.charRects[i].distanceSquaredTo(point) <= 9) {
      return true;
    }
  }
  return false;
}
