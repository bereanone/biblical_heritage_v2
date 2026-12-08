import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:pdfrx/pdfrx.dart';
import 'pdf_object_edit.dart';

class PdfObjectEditOverlay extends StatefulWidget {
  const PdfObjectEditOverlay({
    super.key,
    required this.page,
    required this.size,
    required this.objects,
    required this.onSelect,
    required this.onEditText,
    required this.onTransform,
    required this.onPlace,
    this.selected,
    this.onPanPage,
    this.onHoldText,
    this.onContextMenu,
    this.inserting = false,
    this.busy = false,
  });
  final PdfPage page;
  final Size size;
  final List<PdfEditableObject> objects;
  final PdfEditableObject? selected;
  final bool inserting, busy;
  final ValueChanged<PdfEditableObject?> onSelect;
  final VoidCallback onEditText;
  final ValueChanged<PdfRect> onTransform;
  final ValueChanged<Offset> onPlace;
  final ValueChanged<Offset>? onPanPage, onHoldText, onContextMenu;
  @override
  State<PdfObjectEditOverlay> createState() => _PdfObjectEditOverlayState();
}

class _PdfObjectEditOverlayState extends State<PdfObjectEditOverlay> {
  Rect? _preview;
  @override
  void didUpdateWidget(PdfObjectEditOverlay old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _preview = null;
  }

  void _tap(Offset position) {
    if (widget.busy) return;
    if (widget.inserting) {
      widget.onPlace(position);
      return;
    }
    PdfEditableObject? found;
    for (final object in widget.objects.reversed) {
      if (object.bounds
          .toRect(page: widget.page, scaledPageSize: widget.size)
          .inflate(3)
          .contains(position)) {
        found = object;
        break;
      }
    }
    widget.onSelect(found);
  }

  Widget _pageInteractionBackdrop() => Positioned.fill(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _tap(details.localPosition),
      onSecondaryTapUp:
          widget.busy || widget.inserting || widget.onContextMenu == null
          ? null
          : (details) {
              _tap(details.localPosition);
              widget.onContextMenu!(details.globalPosition);
            },
      onPanUpdate: widget.busy || widget.inserting || widget.onPanPage == null
          ? null
          : (details) => widget.onPanPage!(details.delta),
      onLongPressStart:
          widget.busy || widget.inserting || widget.onHoldText == null
          ? null
          : (details) => widget.onHoldText!(details.globalPosition),
    ),
  );

  void _commit() {
    final rect = _preview;
    setState(() => _preview = null);
    if (rect != null) {
      widget.onTransform(
        rect.toPdfRect(page: widget.page, scaledPageSize: widget.size),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final rect =
        _preview ??
        selected?.bounds.toRect(page: widget.page, scaledPageSize: widget.size);
    return MouseRegion(
      cursor: widget.inserting
          ? SystemMouseCursors.precise
          : SystemMouseCursors.basic,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _pageInteractionBackdrop(),
          if (rect != null && selected != null && !widget.inserting) ...[
            _dragBox(rect, selected),
            if (selected.kind != PdfObjectKind.text)
              for (final handle in [
                const Offset(0, 0),
                const Offset(.5, 0),
                const Offset(1, 0),
                const Offset(0, .5),
                const Offset(1, .5),
                const Offset(0, 1),
                const Offset(.5, 1),
                const Offset(1, 1),
              ])
                _resizeHandle(rect, handle),
          ],
        ],
      ),
    );
  }

  Widget _dragBox(Rect rect, PdfEditableObject selected) => Positioned.fromRect(
    rect: rect.inflate(2),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: widget.busy || widget.onContextMenu == null
          ? null
          : (details) => widget.onContextMenu!(details.globalPosition),
      onTapUp: widget.busy || widget.onContextMenu == null
          ? null
          : (details) => widget.onContextMenu!(details.globalPosition),
      onLongPressStart:
          widget.busy ||
              selected.kind != PdfObjectKind.text ||
              widget.onHoldText == null
          ? null
          : (details) => widget.onHoldText!(details.globalPosition),
      onDoubleTap: widget.busy || selected.kind != PdfObjectKind.text
          ? null
          : widget.onEditText,
      dragStartBehavior: DragStartBehavior.down,
      onPanUpdate: widget.busy
          ? null
          : (details) => _dragSelected(rect, selected, details.delta),
      onPanEnd: widget.busy || selected.kind == PdfObjectKind.text
          ? null
          : (_) => _commit(),
      child: MouseRegion(
        cursor: selected.kind == PdfObjectKind.text
            ? SystemMouseCursors.grab
            : SystemMouseCursors.move,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.primary,
              width: 1.5,
            ),
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .08),
          ),
        ),
      ),
    ),
  );

  void _dragSelected(Rect rect, PdfEditableObject selected, Offset delta) {
    if (selected.kind == PdfObjectKind.text) {
      widget.onPanPage?.call(delta);
    } else {
      setState(() => _preview = (_preview ?? rect).shift(delta));
    }
  }

  Widget _resizeHandle(Rect rect, Offset handle) => Positioned(
    left: rect.left + rect.width * handle.dx - 5,
    top: rect.top + rect.height * handle.dy - 5,
    width: 10,
    height: 10,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onPanUpdate: widget.busy
          ? null
          : (details) {
              var current = _preview ?? rect;
              var l = current.left,
                  t = current.top,
                  r = current.right,
                  b = current.bottom;
              if (handle.dx == 0) l += details.delta.dx;
              if (handle.dx == 1) r += details.delta.dx;
              if (handle.dy == 0) t += details.delta.dy;
              if (handle.dy == 1) b += details.delta.dy;
              if (r - l >= 8 && b - t >= 8) {
                setState(() => _preview = Rect.fromLTRB(l, t, r, b));
              }
            },
      onPanEnd: widget.busy ? null : (_) => _commit(),
      child: MouseRegion(
        cursor: handle.dx == .5
            ? SystemMouseCursors.resizeUpDown
            : handle.dy == .5
            ? SystemMouseCursors.resizeLeftRight
            : handle.dx == handle.dy
            ? SystemMouseCursors.resizeUpLeftDownRight
            : SystemMouseCursors.resizeUpRightDownLeft,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(color: Theme.of(context).colorScheme.primary),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    ),
  );
}
