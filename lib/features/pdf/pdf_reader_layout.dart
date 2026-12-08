import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

PdfPageLayout pdfHorizontalLayout(List<PdfPage> pages, PdfViewerParams params) {
  final height =
      pages.fold(0.0, (h, p) => math.max(h, p.height)) + params.margin * 2;
  final rects = <Rect>[];
  var x = params.margin;
  for (final p in pages) {
    rects.add(Rect.fromLTWH(x, (height - p.height) / 2, p.width, p.height));
    x += p.width + params.margin;
  }
  return PdfPageLayout(pageLayouts: rects, documentSize: Size(x, height));
}

/// A single cover, then paired pages, with no overlap for mixed page sizes.
PdfPageLayout pdfFacingLayout(List<PdfPage> pages, PdfViewerParams params) {
  final rects = <Rect>[];
  final gap = params.margin;
  var width = gap * 2;
  for (var i = 1; i < pages.length; i += 2) {
    width = math.max(
      width,
      gap * 3 +
          pages[i].width +
          (i + 1 < pages.length ? pages[i + 1].width : 0),
    );
  }
  if (pages.isNotEmpty) width = math.max(width, pages.first.width + gap * 2);
  var y = gap;
  if (pages.isNotEmpty) {
    final p = pages.first;
    rects.add(Rect.fromLTWH((width - p.width) / 2, y, p.width, p.height));
    y += p.height + gap;
  }
  for (var i = 1; i < pages.length; i += 2) {
    final left = pages[i], right = i + 1 < pages.length ? pages[i + 1] : null;
    final pairWidth = left.width + (right == null ? 0 : gap + right.width);
    final x = (width - pairWidth) / 2;
    rects.add(Rect.fromLTWH(x, y, left.width, left.height));
    if (right != null) {
      rects.add(
        Rect.fromLTWH(x + left.width + gap, y, right.width, right.height),
      );
    }
    y += math.max(left.height, right?.height ?? 0) + gap;
  }
  return PdfPageLayout(pageLayouts: rects, documentSize: Size(width, y));
}

/// Move by a full spread in facing mode, including the unpaired cover.
int pdfTurnPage(int page, int count, bool facing, bool forward) {
  if (count < 1) return 1;
  if (!facing) return (page + (forward ? 1 : -1)).clamp(1, count);
  final target = forward
      ? (page == 1 ? 2 : 2 + (((page - 2) ~/ 2) + 1) * 2)
      : (page <= 3 ? 1 : ((page - 2) ~/ 2) * 2);
  return target.clamp(1, count);
}

/// Keep 10% overlap, measured in the actual viewport rather than PDF page units.
/// Dividing by zoom keeps the visual scroll distance constant at every zoom.
Offset pdfScreenScrollTarget({
  required Offset center,
  required Size viewport,
  required double zoom,
  required bool down,
  bool horizontal = false,
}) {
  if (!zoom.isFinite || zoom <= 0 || viewport.isEmpty) return center;
  final distance =
      (down ? 1 : -1) *
      (horizontal ? viewport.width : viewport.height) *
      .9 /
      zoom;
  return horizontal
      ? center.translate(distance, 0)
      : center.translate(0, distance);
}

bool? pdfScreenScrollDirection(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowDown ||
      key == LogicalKeyboardKey.pageDown) {
    return true;
  }
  if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
    return false;
  }
  return null;
}

bool? pdfHorizontalScrollDirection(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowRight) return true;
  if (key == LogicalKeyboardKey.arrowLeft) return false;
  return null;
}
