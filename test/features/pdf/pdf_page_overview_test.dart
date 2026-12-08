import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/pdf/pdf_page_overview.dart';

void main() {
  for (final width in [900.0, 1400.0]) {
    testWidgets('page previews fill multiple columns at desktop width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? opened;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: PdfPageOverview(
            document: null,
            pageCount: 378,
            currentPage: 1,
            bookmarks: const [2],
            onPage: (page) => opened = page,
            onClose: () => closed = true,
          ),
        ),
      );
      await tester.pump();
      final first = find.byKey(const ValueKey('pdf-overview-page-1'));
      final second = find.byKey(const ValueKey('pdf-overview-page-2'));
      expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
      expect(
        tester.getTopLeft(second).dx,
        greaterThan(tester.getTopLeft(first).dx),
      );
      expect(find.byType(InkWell).evaluate().length, lessThan(30));
      await tester.tap(second);
      expect(opened, 2);
      await tester.tap(find.text('Back to document'));
      expect(closed, true);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('overview opens near the current page in a large PDF', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PdfPageOverview(
          document: null,
          pageCount: 378,
          currentPage: 250,
          bookmarks: const [],
          onPage: (_) {},
          onClose: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('pdf-overview-page-250')), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-overview-page-1')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
