import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_document_actions.dart';

import 'loading_pdf_engine.dart';

void main() {
  setUp(stubPdfSupportDirectory);
  for (final width in [700.0, 900.0]) {
    testWidgets(
      'PDF has a visible Save copy button at width $width',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final original = PdfrxEntryFunctions.instance;
        PdfrxEntryFunctions.instance = LoadingPdfEngine();
        addTearDown(() => PdfrxEntryFunctions.instance = original);
        tester.view.physicalSize = Size(width, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var saves = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MobilePdfReview(
              file: File('/books/original.pdf'),
              title: 'Original',
              allowEdit: true,
              allowInsert: false,
              rememberReadingPosition: false,
              onSaveCopy: () async {
                saves++;
                return true;
              },
            ),
          ),
        );
        await pumpPdfWorkspace(tester);
        await tester.pump();
        expect(find.text('Save copy…'), findsOneWidget);
        expect(find.text('Read'), findsWidgets);
        expect(find.text('Edit'), findsOneWidget);
        expect(find.text('Edit manuscript'), findsNothing);
        await tester.tap(find.text('Save copy…'));
        await tester.pump();
        expect(saves, 1);
        expect(find.text('PDF copy saved.'), findsOneWidget);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(saves, 2);
        await tester.tap(find.byTooltip('Reading options'));
        await tester.pumpAndSettle();
        expect(find.text('Back to document'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      skip: !Platform.isMacOS,
    );
  }

  testWidgets(
    'save cancellation keeps the PDF open without reporting saved',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final original = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = LoadingPdfEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = original);
      await tester.pumpWidget(
        MaterialApp(
          home: MobilePdfReview(
            file: File('/books/original.pdf'),
            title: 'Original',
            allowEdit: true,
            allowInsert: false,
            rememberReadingPosition: false,
            onSaveCopy: () async => false,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Save copy…'));
      await tester.pump();
      expect(find.byType(MobilePdfReview), findsOneWidget);
      expect(find.text('PDF copy saved.'), findsNothing);
      expect(find.text('Save copy…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isMacOS,
  );

  testWidgets('edit status fits small windows without hiding the workflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfDocumentModeBar(
            editing: true,
            busy: false,
            dirty: true,
            placing: true,
            onRead: () {},
            onEdit: () {},
            onCancelPlacement: () {},
          ),
        ),
      ),
    );
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Unsaved PDF changes'), findsOneWidget);
    expect(find.text('Edit manuscript'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
