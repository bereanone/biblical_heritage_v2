import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';

import 'loading_pdf_engine.dart';
import 'pdf_mobile_pinch_test.dart'
    show GestureDocument, GesturePage, GestureEngine;

class SelectionTextPage extends GesturePage {
  SelectionTextPage(super.document);
  @override
  bool get isLoaded => true;
  static const firstLine = 'Alpha beta gamma delta epsilon zeta';
  static const text = '$firstLine\nSecond selected line';
  @override
  Future<PdfPageRawText?> loadText() async => PdfPageRawText(text, [
    for (var i = 0; i < text.length; i++)
      if (i < firstLine.length)
        PdfRect(40 + i * 10, 800, 49 + i * 10, 780)
      else if (i == firstLine.length)
        PdfRect.empty
      else
        PdfRect(
          40 + (i - firstLine.length - 1) * 10,
          760,
          49 + (i - firstLine.length - 1) * 10,
          740,
        ),
  ]);
}

class SelectionTextDocument extends GestureDocument {
  @override
  Future<Uint8List> encodePdf({
    bool incremental = false,
    bool removeSecurity = false,
  }) async =>
      Uint8List.fromList('%PDF-1.7\nedited selection fixture'.codeUnits);
  @override
  List<PdfPage> get pages => _textPages;
  late final List<PdfPage> _textPages = [SelectionTextPage(this)];
}

class SelectionTextEngine extends LoadingPdfEngine {
  final document = SelectionTextDocument();
  @override
  Future<PdfDocument> openFile(
    String path, {
    PdfPasswordProvider? passwordProvider,
    bool firstAttemptByEmptyPassword = true,
    bool useProgressiveLoading = false,
  }) async => document;
}

void main() {
  setUp(stubPdfSupportDirectory);
  testWidgets(
    'holding a picture explains that OCR is needed instead of Select All',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final original = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = GestureEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = original);
      await tester.pumpWidget(
        MaterialApp(
          home: MobilePdfReview(
            file: File('/fixture/image.pdf'),
            title: 'Image page',
            allowInsert: false,
            allowEdit: false,
            rememberReadingPosition: false,
          ),
        ),
      );
      await pumpPdfWorkspace(tester);
      await tester.pumpAndSettle();
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.down(tester.getCenter(find.byType(PdfViewer)));
      await tester.pump(const Duration(milliseconds: 650));
      await pointer.up();
      await tester.pump();
      expect(find.text('Select All'), findsNothing);
      expect(
        find.text(
          'No selectable text at this spot. Text in an image needs OCR.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    skip: !Platform.isMacOS,
  );

  testWidgets(
    'short mouse drag pans; hold then drag selects text without moving the page',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final original = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = SelectionTextEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = original);
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MobilePdfReview(
            file: File('/fixture/drag.pdf'),
            title: 'Drag fixture',
            allowInsert: false,
            allowEdit: true,
            rememberReadingPosition: false,
          ),
        ),
      );
      await pumpPdfWorkspace(tester);
      await tester.pumpAndSettle();
      final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
      final controller = viewer.controller!;
      expect(controller.isReady, true);
      await controller.zoomUp(
        loop: false,
        zoomCenter: controller.centerPosition,
        duration: Duration.zero,
      );
      await controller.zoomUp(
        loop: false,
        zoomCenter: controller.centerPosition,
        duration: Duration.zero,
      );
      await tester.pumpAndSettle();
      final center = tester.getCenter(find.byType(PdfViewer));
      final before = controller.centerPosition;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(center);
      await mouse.moveBy(const Offset(0, -40));
      await tester.pump();
      await mouse.moveBy(const Offset(0, -50));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect((controller.centerPosition - before).distance, greaterThan(10));
      expect(controller.textSelectionDelegate.hasSelectedText, isFalse);
      // Put the text in view and wait for the viewer's real text cache.
      final textRect = controller.calcRectForRectInsidePage(
        pageNumber: 1,
        rect: const PdfRect(40, 800, 380, 780),
      );
      await controller.ensureVisible(
        textRect,
        margin: 60,
        duration: Duration.zero,
      );
      await tester.pumpAndSettle();
      final start = controller.documentToGlobal(
        Offset(textRect.left + 4, textRect.center.dy),
      )!;
      final end = controller.documentToGlobal(
        Offset(textRect.left + 230, textRect.center.dy),
      )!;
      // First hover/tap loads selectable text just as a normal reader does.
      await mouse.moveTo(start);
      await tester.pumpAndSettle();
      final heldPosition = controller.centerPosition;
      await mouse.down(start);
      await tester.pump(const Duration(milliseconds: 650));
      await mouse.moveTo(end);
      await tester.pumpAndSettle();
      await mouse.up();
      await tester.pumpAndSettle();
      final selected = await controller.textSelectionDelegate.getSelectedText();
      expect(selected, contains('Alpha beta gamma'));
      final selectedRange =
          controller.textSelectionDelegate.textSelectionPointRange!;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData')
            copied = call.arguments['text'] as String;
          if (call.method == 'Clipboard.getData') return {'text': copied};
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final right = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await right.down(end);
      await right.up();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(controller.textSelectionDelegate.hasSelectedText, isTrue);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, contains('Alpha beta gamma'));
      // Recreate the range to verify an ordinary outside click separately.
      await controller.textSelectionDelegate.setTextSelectionPointRange(
        selectedRange,
      );
      await tester.pumpAndSettle();
      // The unpainted reader margin is outside the page's own tap recognizer.
      // Clicking it must clear selection without interfering with handle drags.
      await tester.tapAt(
        tester.getTopRight(find.byType(PdfViewer)) + const Offset(-4, 8),
      );
      await tester.pumpAndSettle();
      expect(controller.textSelectionDelegate.hasSelectedText, isFalse);
      await tester.pump(const Duration(milliseconds: 350));
      expect((controller.centerPosition - heldPosition).distance, lessThan(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    skip: !Platform.isMacOS,
  );
}
