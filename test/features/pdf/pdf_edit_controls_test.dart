import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/pdf_edit_controls.dart';
import 'package:studybible2/features/pdf/pdf_object_edit.dart';

class GeometryPage implements PdfPage {
  GeometryPage(this.rotation, {this.width = 400, this.height = 500});
  @override
  final double width, height;
  @override
  final PdfPageRotation rotation;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'right click selects a PDF line and opens its object actions before and after selection',
    (tester) async {
      PdfEditableObject? selected;
      final locations = <Offset>[];
      const object = PdfEditableObject(
        index: 0,
        kind: PdfObjectKind.text,
        bounds: PdfRect(20, 450, 200, 430),
        text: '1981',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 500,
                child: StatefulBuilder(
                  builder: (context, setState) => PdfObjectEditOverlay(
                    page: GeometryPage(PdfPageRotation.none),
                    size: const Size(400, 500),
                    objects: const [object],
                    selected: selected,
                    onSelect: (value) => setState(() => selected = value),
                    onEditText: () {},
                    onTransform: (_) {},
                    onPlace: (_) {},
                    onContextMenu: locations.add,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final right = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await right.down(const Offset(80, 60));
      await right.up();
      await tester.pumpAndSettle();
      expect(selected, object);
      expect(locations, hasLength(1));
      await right.down(const Offset(80, 60));
      await right.up();
      await tester.pumpAndSettle();
      expect(locations, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  for (final rotation in PdfPageRotation.values) {
    test('PDF object bounds round trip with rotation ${rotation.index}', () {
      final page = GeometryPage(
        rotation,
        width: rotation.index.isOdd ? 500 : 400,
        height: rotation.index.isOdd ? 400 : 500,
      );
      const bounds = PdfRect(40, 420, 180, 380);
      final display = bounds.toRect(
        page: page,
        scaledPageSize: Size(page.width * .7, page.height * .7),
      );
      final recovered = display.toPdfRect(
        page: page,
        scaledPageSize: Size(page.width * .7, page.height * .7),
      );
      expect(recovered.left, closeTo(bounds.left, .0001));
      expect(recovered.top, closeTo(bounds.top, .0001));
      expect(recovered.right, closeTo(bounds.right, .0001));
      expect(recovered.bottom, closeTo(bounds.bottom, .0001));
    });
  }
  testWidgets(
    'images can be selected, dragged and resized in PDF page coordinates',
    (tester) async {
      final page = GeometryPage(PdfPageRotation.none);
      const object = PdfEditableObject(
        index: 2,
        kind: PdfObjectKind.image,
        bounds: PdfRect(20, 450, 200, 430),
        text: 'Editable line',
      );
      PdfEditableObject? selected;
      PdfRect? moved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 500,
                child: StatefulBuilder(
                  builder: (context, setState) => PdfObjectEditOverlay(
                    page: page,
                    size: const Size(400, 500),
                    objects: const [object],
                    selected: selected,
                    onSelect: (value) => setState(() => selected = value),
                    onEditText: () {},
                    onPlace: (_) {},
                    onTransform: (value) => moved = value,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(80, 60));
      await tester.pump();
      expect(selected, object);
      await tester.dragFrom(const Offset(80, 60), const Offset(30, 20));
      await tester.pump();
      expect(moved, isNotNull);
      expect(moved!.left, closeTo(50, 1));
      expect(moved!.top, closeTo(430, 1));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(200, 70), const Offset(30, 10));
      await tester.pumpAndSettle();
      expect(moved!.width, closeTo(210, 1));
      expect(moved!.height, closeTo(30, 1));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'text editor validates inputs and returns explicit font and size',
    (tester) async {
      PdfTextEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showPdfTextEditor(context);
                },
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(
        find.text('Enter text and a size from 1 to 500 points.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Text'),
        'New PDF text',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Size (pt)'), '18');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(result?.text, 'New PDF text');
      expect(result?.size, 18);
      expect(result?.font, 'Arial');
    },
  );

  testWidgets(
    'Delete and Backspace remove only a focused selected PDF object',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final input = TextEditingController(text: 'Keep');
      addTearDown(input.dispose);
      var deleted = 0;
      final screens = <bool>[];
      final horizontalScreens = <bool>[];
      var enabled = true;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return PdfObjectKeyboardScope(
                focusNode: focus,
                enabled: enabled,
                onDelete: () => deleted++,
                onScrollScreen: screens.add,
                onScrollHorizontal: horizontalScreens.add,
                child: Scaffold(body: TextField(controller: input)),
              );
            },
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(deleted, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      expect(screens, [true, false]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(horizontalScreens, [true, false]);
      // Editing characters must not delete the selected native PDF object.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      input.selection = const TextSelection.collapsed(offset: 4);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      expect(input.text, 'Kee');
      expect(deleted, 2);
      rebuild(() => enabled = false);
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(deleted, 2);
    },
  );

  testWidgets('object Delete shortcut does not run behind a modal dialog', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var deleted = 0;
    late BuildContext routeContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            routeContext = context;
            return PdfObjectKeyboardScope(
              focusNode: focus,
              enabled: true,
              onDelete: () => deleted++,
              child: const Scaffold(body: Text('PDF')),
            );
          },
        ),
      ),
    );
    showDialog<void>(
      context: routeContext,
      builder: (_) => const AlertDialog(title: Text('A dialog')),
    );
    await tester.pumpAndSettle();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(deleted, 0);
  });

  for (final directDelete in [false, true]) {
    testWidgets(
      directDelete
          ? 'existing line has an explicit Delete line action'
          : 'clearing existing text applies as a line deletion',
      (tester) async {
        PdfTextEdit? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await showPdfTextEditor(
                      context,
                      object: const PdfEditableObject(
                        index: 0,
                        kind: PdfObjectKind.text,
                        bounds: PdfRect(10, 40, 100, 20),
                        text: 'Existing line',
                      ),
                    );
                  },
                  child: const Text('Edit line'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Edit line'));
        await tester.pumpAndSettle();
        if (directDelete) {
          await tester.tap(find.text('Delete line'));
        } else {
          await tester.enterText(find.widgetWithText(TextField, 'Text'), '');
          // Font size has no bearing on removing a line.
          await tester.enterText(
            find.widgetWithText(TextField, 'Size (pt)'),
            '',
          );
          await tester.tap(find.text('Apply'));
        }
        await tester.pumpAndSettle();
        expect(result, isNotNull);
        expect(result!.text, isEmpty);
        expect(find.text('Edit PDF text'), findsNothing);
      },
    );
  }
}
