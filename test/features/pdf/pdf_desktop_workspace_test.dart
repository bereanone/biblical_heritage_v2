import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/pdf_contents.dart';
import 'package:studybible2/features/pdf/pdf_desktop_controls.dart';
import 'package:studybible2/features/pdf/pdf_reading_state.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';

class ContentsPage implements PdfPage {
  ContentsPage(this.pageNumber, this.text, this.links);
  @override
  final int pageNumber;
  final PdfPageRawText? text;
  final List<PdfLink> links;
  @override
  Future<PdfPageRawText?> loadText() async => text;
  @override
  Future<List<PdfLink>> loadLinks({
    bool compact = false,
    bool enableAutoLinkDetection = true,
  }) async => links;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ContentsDocument implements PdfDocument {
  ContentsDocument(this._pages, {this.outline = const []});
  final List<PdfPage> _pages;
  bool loaded = false;
  @override
  List<PdfPage> get pages => loaded
      ? _pages
      : [for (final p in _pages) ContentsPage(p.pageNumber, null, [])];
  final List<PdfOutlineNode> outline;
  @override
  Future<void> loadPagesProgressively<T>({
    PdfPageLoadingCallback<T>? onPageLoadProgress,
    T? data,
    Duration loadUnitDuration = const Duration(milliseconds: 250),
  }) async {
    loaded = true;
  }

  @override
  Future<List<PdfOutlineNode>> loadOutline() async => outline;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'linked contents preserves authored labels and destinations without touching PDF',
    () async {
      const content = 'Contents\nOne\nTwo\nThree';
      final rects = [
        for (var i = 0; i < content.length; i++)
          PdfRect(i * 10, 20, i * 10 + 9, 10),
      ];
      final links = [
        for (final range in [(9, 12), (13, 16), (17, 22)])
          PdfLink([
            PdfRect(range.$1 * 10, 21, range.$2 * 10, 9),
          ], dest: PdfDest(range.$1, PdfDestCommand.fit, null)),
      ];
      final raw = PdfPageRawText(content, rects);
      final nodes = await loadPdfContents(
        ContentsDocument([
          ContentsPage(1, null, []),
          ContentsPage(2, raw, links),
          ContentsPage(3, PdfPageRawText('Body text', []), []),
        ]),
      );
      expect(nodes.map((n) => n.title), ['One', 'Two', 'Three']);
      expect(nodes.map((n) => n.dest), links.map((l) => l.dest));
    },
  );

  test(
    'ordinary body links are not mistaken for a table of contents',
    () async {
      final doc = ContentsDocument([
        ContentsPage(1, PdfPageRawText('An ordinary paragraph', []), [
          for (var i = 1; i < 5; i++)
            PdfLink([], dest: PdfDest(i, PdfDestCommand.fit, null)),
        ]),
      ]);
      expect(await loadPdfContents(doc), isEmpty);
      const node = PdfOutlineNode(
        title: 'Author outline',
        dest: null,
        children: [],
      );
      expect(await loadPdfContents(ContentsDocument([], outline: [node])), [
        node,
      ]);
    },
  );

  for (final width in [700.0, 900.0, 1400.0]) {
    testWidgets(
      'desktop controls fit width $width and act on reading commands',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        bool? fit;
        PdfReadingLayout? layout;
        var pageRequests = 0;
        final screenRequests = <bool>[];
        final horizontalRequests = <bool>[];
        var pageTurns = 0;
        var backRequests = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(AppThemeMode.night),
            home: Scaffold(
              body: PdfDesktopToolbar(
                controller: PdfViewerController(),
                page: 4,
                pageCount: 40,
                layout: PdfReadingLayout.continuous,
                onPage: () => pageRequests++,
                onScroll: screenRequests.add,
                onScrollHorizontal: horizontalRequests.add,
                onPrevious: () => pageTurns--,
                onNext: () => pageTurns++,
                onBack: () => backRequests++,
                onForward: null,
                onFit: (value) => fit = value,
                onLayout: (value) => layout = value,
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Scroll down one screen'));
        await tester.tap(find.byTooltip('Scroll up one screen'));
        expect(screenRequests, [true, false]);
        await tester.tap(find.byTooltip('Scroll right one screen'));
        await tester.tap(find.byTooltip('Scroll left one screen'));
        expect(horizontalRequests, [true, false]);
        expect(pageTurns, 0);
        await tester.tap(find.byTooltip('Next page'));
        expect(pageTurns, 1);
        final toolbar = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(PdfDesktopToolbar),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(
          (toolbar.decoration as BoxDecoration).color,
          buildAppTheme(AppThemeMode.night).colorScheme.surface,
        );
        await tester.ensureVisible(find.text('Fit page'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fit page'));
        expect(fit, false);
        await tester.ensureVisible(find.text('Fit width'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fit width'));
        expect(fit, true);
        await tester.ensureVisible(find.byTooltip('Go to page'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Go to page'));
        expect(pageRequests, 1);
        await tester.ensureVisible(find.byTooltip('Back to previous location'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back to previous location'));
        expect(backRequests, 1);
        await tester.ensureVisible(find.text('Continuous'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continuous'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Two pages'));
        await tester.pumpAndSettle();
        expect(layout, PdfReadingLayout.facing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
