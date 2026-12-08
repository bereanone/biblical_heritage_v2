import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_page_overview.dart';
import 'package:studybible2/features/pdf/pdf_review.dart';

import 'loading_pdf_engine.dart';

void main() {
  for (final shortcut in [false, true]) {
    testWidgets(
      'DOCX Read preview keeps its source identity and returns to Edit; shortcut=$shortcut',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final engine = PdfrxEntryFunctions.instance;
        PdfrxEntryFunctions.instance = LoadingPdfEngine();
        addTearDown(() => PdfrxEntryFunctions.instance = engine);
        tester.view.physicalSize = const Size(900, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const files = MethodChannel('studybible/journal_files');
        var pdfExports = 0;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(files, (
          call,
        ) async {
          pdfExports++;
          return null;
        });
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            files,
            null,
          ),
        );
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (value) {
                context = value;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        var edits = 0;
        final route = reviewPdf(
          context,
          title: 'Wives',
          bytes: Uint8List.fromList('%PDF-1.7\nfixture'.codeUnits),
          editingDocumentId: 'wives-document',
          documentReadPreview: true,
          sourceDocumentName: 'Wives.docx',
          onEditDocument: (_, _) async {
            edits++;
            return true;
          },
        );
        await tester.runAsync(() async {
          for (
            var i = 0;
            i < 100 && find.byType(MobilePdfReview).evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        expect(find.byType(MobilePdfReview), findsOneWidget);
        await pumpPdfWorkspace(tester);
        await tester.pump();
        final viewer = tester.widget<MobilePdfReview>(
          find.byType(MobilePdfReview),
        );
        expect(viewer.isDocumentReadPreview, true);
        expect(viewer.sourceDocumentName, 'Wives.docx');
        expect(find.text('Wives'), findsOneWidget);
        expect(find.text('Wives.pdf'), findsNothing);
        expect(find.text('READ VIEW · Wives.docx'), findsOneWidget);
        expect(
          find.text('Reading preview · Wives.docx remains editable'),
          findsOneWidget,
        );
        expect(find.text('PDF export preview'), findsNothing);
        expect(
          find.textContaining('This PDF has no linked contents'),
          findsNothing,
        );
        expect(find.text('Save PDF…'), findsNothing);
        expect(find.text('Edit document'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(
                find.widgetWithText(TextButton, 'Edit document'),
              )
              .onPressed,
          isNotNull,
        );
        if (shortcut) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        } else {
          await tester.tap(find.text('Edit document'));
        }
        await tester.runAsync(() async {
          for (
            var i = 0;
            i < 100 && find.byType(MobilePdfReview).evaluate().isNotEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();
        expect(edits, 1);
        expect(
          pdfExports,
          0,
          reason: 'Save in Read view must not create a PDF',
        );
        expect(find.byType(MobilePdfReview), findsNothing);
        await route;
        expect(tester.takeException(), isNull);
      },
      skip: !Platform.isMacOS,
    );
  }

  testWidgets('All pages returns to reading view, not the editable document', (
    tester,
  ) async {
    var closes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfPageOverview(
            document: null,
            pageCount: 0,
            currentPage: 1,
            bookmarks: const [],
            backLabel: 'Back to reading view',
            onPage: (_) {},
            onClose: () => closes++,
          ),
        ),
      ),
    );
    expect(find.text('Back to reading view'), findsOneWidget);
    expect(find.text('Back to document'), findsNothing);
    await tester.tap(find.text('Back to reading view'));
    expect(closes, 1);
  });
}
