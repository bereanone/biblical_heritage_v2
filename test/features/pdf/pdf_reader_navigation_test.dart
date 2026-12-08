import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_reader_layout.dart';

class SizedPdfPage implements PdfPage {
  SizedPdfPage(this.width, this.height);
  @override
  final double width;
  @override
  final double height;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('page turns advance full spreads and retain the cover', () {
    expect(pdfTurnPage(1, 40, true, true), 2);
    expect(pdfTurnPage(2, 40, true, true), 4);
    expect(pdfTurnPage(3, 40, true, true), 4);
    expect(pdfTurnPage(4, 40, true, false), 2);
    expect(pdfTurnPage(2, 40, true, false), 1);
    expect(pdfTurnPage(40, 40, true, true), 40);
    expect(pdfTurnPage(2, 40, false, true), 3);
  });
  test(
    'horizontal and facing layouts retain every mixed-size page without overlaps',
    () {
      final pages = [
        SizedPdfPage(600, 800),
        SizedPdfPage(400, 700),
        SizedPdfPage(900, 600),
        SizedPdfPage(500, 1000),
      ];
      for (final layout in [
        pdfHorizontalLayout(pages, const PdfViewerParams()),
        pdfFacingLayout(pages, const PdfViewerParams()),
      ]) {
        expect(layout.pageLayouts, hasLength(pages.length));
        for (var i = 0; i < pages.length; i++) {
          final rect = layout.pageLayouts[i];
          expect(rect.size, Size(pages[i].width, pages[i].height));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(layout.documentSize.width));
          expect(rect.bottom, lessThanOrEqualTo(layout.documentSize.height));
          for (var j = i + 1; j < pages.length; j++) {
            expect(rect.overlaps(layout.pageLayouts[j]), false);
          }
        }
      }
    },
  );
  for (final width in [320.0, 390.0, 900.0]) {
    testWidgets('outline and bookmarks navigate at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? page;
      PdfDest? selected;
      const dest = PdfDest(12, PdfDestCommand.fit, null);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 245,
              child: PdfNavigationPanel(
                document: null,
                outline: const [
                  PdfOutlineNode(
                    title: 'Chapter Two',
                    dest: dest,
                    children: [],
                  ),
                ],
                page: 1,
                bookmarks: const [4, 12],
                onPage: (p) => page = p,
                onDestination: (d) => selected = d,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Contents'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Chapter Two'));
      expect(selected, dest);
      await tester.tap(find.text('Bookmarks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Page 12'));
      expect(page, 12);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
