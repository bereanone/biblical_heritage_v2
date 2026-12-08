import 'loading_pdf_engine.dart' show pumpPdfWorkspace;
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_edit_controls.dart';
import 'package:studybible2/features/pdf/pdf_object_edit.dart';

import 'pdf_edit_controls_test.dart' show GeometryPage;
import 'pdf_press_drag_test.dart' show SelectionTextEngine;

class _Support extends PathProviderPlatform {
  _Support(this.root);
  final Directory root;
  @override
  Future<String> getApplicationSupportPath() async => root.path;
}

class _Editor extends PdfObjectEditor {
  var transforms = 0;
  final deletions = <String>[];
  @override
  Future<void> deleteTextSelection(
    PdfDocument document,
    List<PdfPageTextRange> ranges,
  ) async {
    deletions.add(ranges.map((range) => range.text).join("\n"));
  }

  @override
  Future<bool> canModify(PdfDocument document) async => true;
  @override
  Future<List<PdfEditableObject>> objects(
    PdfDocument document,
    int number,
  ) async => const [
    PdfEditableObject(
      index: 0,
      kind: PdfObjectKind.text,
      bounds: PdfRect(40, 800, 380, 780),
      text: 'Alpha beta gamma delta epsilon zeta',
    ),
    PdfEditableObject(
      index: 1,
      kind: PdfObjectKind.text,
      bounds: PdfRect(40, 760, 240, 740),
      text: 'Second selected line',
    ),
  ];
  @override
  Future<void> transform(
    PdfDocument document,
    int number,
    PdfEditableObject object,
    PdfRect area,
  ) async {
    transforms++;
  }
}

void main() {
  for (final trigger in ['read', 'menu', 'toolbar', 'keyboard']) {
    final editing = trigger != 'read';
    testWidgets(
      'tap either selected line opens menu and preserves the full range; mode=$trigger',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final originalEngine = PdfrxEntryFunctions.instance;
        final originalPaths = PathProviderPlatform.instance;
        final engine = SelectionTextEngine();
        PdfrxEntryFunctions.instance = engine;
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('pdf-selection-tap-'),
        ))!;
        PathProviderPlatform.instance = _Support(root);
        addTearDown(() async {
          PdfrxEntryFunctions.instance = originalEngine;
          PathProviderPlatform.instance = originalPaths;
          await root.delete(recursive: true);
        });
        final file = File('${root.path}/two-lines.pdf');
        await tester.runAsync(() => file.writeAsString('%PDF-1.7\nfixture'));
        tester.view.physicalSize = const Size(1000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final editor = _Editor();
        await tester.pumpWidget(
          MaterialApp(
            home: MobilePdfReview(
              file: file,
              title: 'Two lines',
              allowInsert: false,
              allowEdit: true,
              objectEditor: editor,
              rememberReadingPosition: false,
            ),
          ),
        );
        await pumpPdfWorkspace(tester);
        await tester.pumpAndSettle();
        if (editing) {
          await tester.tap(find.text('Edit'));
          await tester.runAsync(() async {
            for (
              var i = 0;
              i < 100 && find.byType(PdfObjectEditOverlay).evaluate().isEmpty;
              i++
            ) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              await tester.pump(const Duration(milliseconds: 20));
            }
          });
          await tester.pumpAndSettle();
          expect(find.byType(PdfObjectEditOverlay), findsWidgets);
        }
        final controller = tester
            .widget<PdfViewer>(find.byType(PdfViewer))
            .controller!;
        final text = await engine.document.pages.first.loadStructuredText();
        final range = PdfTextSelectionRange.fromPoints(
          PdfTextSelectionPoint(text, text.fullText.indexOf('Alpha')),
          PdfTextSelectionPoint(
            text,
            text.fullText.indexOf('Second selected line') +
                'Second selected line'.length -
                1,
          ),
        );
        await controller.textSelectionDelegate.setTextSelectionPointRange(
          range,
        );
        await tester.pumpAndSettle();
        final selected = await controller.textSelectionDelegate
            .getSelectedText();
        expect(selected, contains('Second selected line'));
        expect(find.byType(PdfObjectEditOverlay), findsNothing);
        for (final word in ['Alpha', 'Second']) {
          final bounds = controller.calcRectForRectInsidePage(
            pageNumber: 1,
            rect: text.charRects[text.fullText.indexOf(word) + 2],
          );
          await controller.ensureVisible(
            bounds,
            duration: Duration.zero,
            margin: 40,
          );
          await tester.pumpAndSettle();
          final point = controller.documentToGlobal(bounds.center)!;
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.down(point);
          await mouse.up();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(
            find.byType(PopupMenuItem<ContextMenuButtonItem>),
            findsWidgets,
          );
          expect(find.text('Copy'), findsOneWidget);
          expect(find.text('Delete'), editing ? findsOneWidget : findsNothing);
          expect(
            await controller.textSelectionDelegate.getSelectedText(),
            selected,
          );
          expect(editor.transforms, 0);
          if (editing && word == 'Second') {
            expect(find.text('Delete text'), findsOneWidget);
            if (trigger == 'menu') {
              await tester.tap(find.text('Delete'));
            } else {
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              await tester.pumpAndSettle();
              if (trigger == 'toolbar') {
                await tester.ensureVisible(find.text('Delete text'));
                await tester.pumpAndSettle();
                await tester.tap(find.text('Delete text'));
              } else {
                await tester.sendKeyEvent(LogicalKeyboardKey.delete);
              }
            }
            await tester.runAsync(() async {
              for (var i = 0; i < 100; i++) {
                await Future<void>.delayed(const Duration(milliseconds: 10));
                await tester.pump(const Duration(milliseconds: 20));
                if (editor.deletions.isNotEmpty &&
                    tester
                            .widget<IconButton>(
                              find.byWidgetPredicate(
                                (widget) =>
                                    widget is IconButton &&
                                    widget.tooltip == 'Undo PDF edit',
                              ),
                            )
                            .onPressed !=
                        null)
                  break;
              }
            });
            expect(editor.deletions, [selected]);
            expect(
              tester
                  .widget<IconButton>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is IconButton &&
                          widget.tooltip == 'Undo PDF edit',
                    ),
                  )
                  .onPressed,
              isNotNull,
            );
          } else {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      skip: !Platform.isMacOS,
    );
  }

  testWidgets(
    'a text object has no stretch handles and dragging it pans the page',
    (tester) async {
      final pans = <Offset>[];
      var transforms = 0, menus = 0, holds = 0;
      const object = PdfEditableObject(
        index: 0,
        kind: PdfObjectKind.text,
        bounds: PdfRect(20, 450, 200, 430),
        text: 'Selected text',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 500,
                child: PdfObjectEditOverlay(
                  page: GeometryPage(PdfPageRotation.none),
                  size: const Size(400, 500),
                  objects: const [object],
                  selected: object,
                  onSelect: (_) {},
                  onEditText: () {},
                  onPlace: (_) {},
                  onTransform: (_) => transforms++,
                  onPanPage: pans.add,
                  onContextMenu: (_) => menus++,
                  onHoldText: (_) => holds++,
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is MouseRegion &&
              [
                SystemMouseCursors.resizeUpDown,
                SystemMouseCursors.resizeLeftRight,
                SystemMouseCursors.resizeUpLeftDownRight,
                SystemMouseCursors.resizeUpRightDownLeft,
              ].contains(widget.cursor),
        ),
        findsNothing,
      );
      await tester.tapAt(const Offset(80, 60));
      await tester.pump(const Duration(milliseconds: 350));
      expect(menus, 1);
      final hold = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await hold.down(const Offset(80, 60));
      await tester.pump(const Duration(milliseconds: 650));
      await hold.up();
      await tester.pumpAndSettle();
      expect(holds, 1);
      await tester.dragFrom(const Offset(200, 70), const Offset(40, 20));
      await tester.pumpAndSettle();
      expect(pans, isNotEmpty);
      expect(transforms, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
