import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/pdf/pdf_reader_layout.dart';

void main() {
  for (final zoom in [.5, .75, 1.0, 1.21, 1.5, 2.0, 3.0]) {
    test(
      'one visible screen at zoom $zoom, preserving zoom and horizontal position',
      () {
        const center = Offset(400, 1200);
        const viewport = Size(700, 480);
        final down = pdfScreenScrollTarget(
          center: center,
          viewport: viewport,
          zoom: zoom,
          down: true,
        );
        expect((down.dy - center.dy) * zoom, closeTo(480 * .9, .00001));
        expect(down.dx, center.dx);
        expect(
          pdfScreenScrollTarget(
            center: down,
            viewport: viewport,
            zoom: zoom,
            down: false,
          ).dy,
          closeTo(center.dy, .00001),
        );
        final resized = pdfScreenScrollTarget(
          center: center,
          viewport: const Size(700, 800),
          zoom: zoom,
          down: true,
        );
        expect((resized.dy - center.dy) * zoom, closeTo(800 * .9, .00001));
      },
    );
  }
  test('vertical arrow and Page keys use screen scrolling', () {
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.arrowDown), true);
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.pageDown), true);
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.arrowUp), false);
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.pageUp), false);
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.delete), isNull);
    expect(pdfScreenScrollDirection(LogicalKeyboardKey.arrowRight), isNull);
  });

  for (final zoom in [.5, .75, 1.0, 1.21, 2.0, 3.0, 5.0, 8.0]) {
    test(
      'horizontal screen movement at zoom $zoom preserves vertical position',
      () {
        const center = Offset(1200, 1700), viewport = Size(674, 456);
        final right = pdfScreenScrollTarget(
          center: center,
          viewport: viewport,
          zoom: zoom,
          down: true,
          horizontal: true,
        );
        expect((right.dx - center.dx) * zoom, closeTo(674 * .9, .00001));
        expect(right.dy, center.dy);
        expect(
          pdfScreenScrollTarget(
            center: right,
            viewport: viewport,
            zoom: zoom,
            down: false,
            horizontal: true,
          ).dx,
          closeTo(center.dx, .00001),
        );
        final wider = pdfScreenScrollTarget(
          center: center,
          viewport: const Size(1000, 456),
          zoom: zoom,
          down: true,
          horizontal: true,
        );
        expect((wider.dx - center.dx) * zoom, closeTo(1000 * .9, .00001));
      },
    );
  }
  test('horizontal arrow keys map to horizontal screen scrolling', () {
    expect(pdfHorizontalScrollDirection(LogicalKeyboardKey.arrowLeft), false);
    expect(pdfHorizontalScrollDirection(LogicalKeyboardKey.arrowRight), true);
    expect(pdfHorizontalScrollDirection(LogicalKeyboardKey.arrowDown), isNull);
  });
}
