import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_review.dart';
import 'loading_pdf_engine.dart';

void main() {
  for (final save in [true, false]) {
    testWidgets('Mac export preview uses in-app reader; save=$save', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final engine = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = LoadingPdfEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = engine);
      const files = MethodChannel('studybible/journal_files'),
          pdf = MethodChannel('studybible/pdf_review');
      final messenger = tester.binding.defaultBinaryMessenger;
      final bytes = Uint8List.fromList('%PDF-1.7\nfixture'.codeUnits);
      var saves = 0;
      messenger.setMockMethodCallHandler(pdf, (call) async {
        fail(
          'Export must not open the separate native review window: ${call.method}',
        );
      });
      messenger.setMockMethodCallHandler(files, (call) async {
        expect(call.method, 'saveDocument');
        expect(call.arguments['name'], 'Manuscript.pdf');
        expect(call.arguments['bytes'], bytes);
        saves++;
        return save
            ? {
                'original': {
                  'path': '/books/Manuscript.pdf',
                  'name': 'Manuscript.pdf',
                },
              }
            : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(files, null));
      addTearDown(() => messenger.setMockMethodCallHandler(pdf, null));
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      var completed = false;
      final result =
          reviewPdf(
            context,
            title: 'Manuscript',
            bytes: bytes,
            rememberJournalLocation: true,
          ).then((value) {
            completed = true;
            return value;
          });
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
      final viewer = tester.widget<MobilePdfReview>(
        find.byType(MobilePdfReview),
      );
      expect(viewer.isExportPreview, true);
      expect(viewer.rememberReadingPosition, false);
      expect(await tester.runAsync(() => viewer.file.readAsBytes()), bytes);
      final temporary = viewer.file.parent;
      // Printed TOC links need an explicit handler in pdfrx.
      expect(
        tester
            .widget<PdfViewer>(find.byType(PdfViewer))
            .params
            .linkHandlerParams,
        isNotNull,
      );
      await tester.tap(find.byTooltip('Save PDF…'));
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 &&
              (saves == 0 ||
                  find.byIcon(Icons.hourglass_empty).evaluate().isNotEmpty);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(saves, 1);
      expect(find.byIcon(Icons.hourglass_empty), findsNothing);
      expect(find.byType(MobilePdfReview), findsOneWidget);
      await tester.tap(find.byTooltip('Close PDF'));
      await tester.pumpAndSettle();
      expect(find.byType(MobilePdfReview), findsNothing);
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && !completed; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(completed, true);
      final reviewed = await result;
      expect(reviewed?.saved, save);
      expect(await tester.runAsync(() => temporary.exists()), false);
      expect(tester.takeException(), isNull);
    }, skip: !Platform.isMacOS);
  }
}
