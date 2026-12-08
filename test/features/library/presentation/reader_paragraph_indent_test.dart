import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/features/library/data/library_document_canonicalizer.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/features/library/presentation/library_document_controller.dart';
import 'package:studybible2/features/library/presentation/library_book_reader_screen.dart';
import 'package:studybible2/features/library/presentation/reader_paragraph_indent.dart';
import 'package:studybible2/features/library/presentation/reader_tilt_autoscroll_controller.dart';

void main() {
  test(
    'indent remains display-only, with source coordinates for backward selection',
    () {
      expect(libraryFirstLineIndent.length, 5);
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: 'CIS 30.1',
          isParagraph: true,
        ),
        libraryFirstLineIndent,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: 'WOR 30.1',
          isParagraph: true,
        ),
        isEmpty,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: 'CIS 30.1',
          isParagraph: false,
        ),
        isEmpty,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: 'CIS 30.1',
          isParagraph: true,
          alignment: 'center',
        ),
        isEmpty,
      );
      expect(
        librarySourceSelectionFromDisplay(
          const TextSelection(
            baseOffset: 11,
            extentOffset: 5,
            isDirectional: true,
          ),
          prefixLength: 5,
        ),
        const TextSelection(
          baseOffset: 6,
          extentOffset: 0,
          isDirectional: true,
        ),
      );
    },
  );

  test(
    'direct EPUB word hits keep original token indexes after the visual indent',
    () {
      const text =
          'Within the golden walls of the tabernacle, priests performed a work.';
      const style = TextStyle(fontSize: 18, height: 1.6);
      final painter = TextPainter(
        text: const TextSpan(
          text: '$libraryFirstLineIndent$text',
          style: style,
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 260);
      for (final target in [('Within', 1), ('golden', 3), ('performed', 9)]) {
        final start = libraryFirstLineIndent.length + text.indexOf(target.$1);
        final boxes = painter.getBoxesForSelection(
          TextSelection(
            baseOffset: start,
            extentOffset: start + target.$1.length,
          ),
        );
        expect(
          hitTestLibraryInteractiveEpubTokenIndex(
            html: '<p>$text</p>',
            fallbackText: text,
            baseStyle: style,
            maxWidth: 260,
            localPosition: boxes.first.toRect().center,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.start,
            displayPrefix: libraryFirstLineIndent,
          ),
          target.$2,
        );
      }
    },
  );

  testWidgets(
    'Cross indents visually while tapped words and stored references retain source positions',
    (tester) async {
      const paragraph =
          'Within the golden walls of the tabernacle, priests of divine appointment performed a work representing in types and symbols the plan of redemption.';
      final setup = (await tester.runAsync(() async {
        sqfliteFfiInit();
        final dir = await Directory.systemTemp.createTemp('cross_indent_');
        final db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
        await ELibrarySchema.ensure(db);
        final file = File('${dir.path}/book.html');
        await file.writeAsString(
          '<h1>Chapter Two</h1><p data-refcode="CIS 30.1">$paragraph</p><p style="text-align:center">A centered poem.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'cross-indent',
          source: file,
        );
        final controller = LibraryDocumentController(
          libraryItemId: 'cross-indent',
          repository: LibraryDocumentRepository(db),
        );
        await controller.initialize();
        return (dir: dir, db: db, controller: controller);
      }))!;
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: CanonicalLibraryDocumentBody(
                controller: setup.controller,
                autoScrollTarget: CallbackReaderAutoScrollTarget(),
                onVisibleOrderChanged: (_) {},
                textColor: Colors.black,
                onSelectionChanged: (block, selection) {
                  if (!selection.isCollapsed)
                    selected = block.plainText.substring(
                      selection.start,
                      selection.end,
                    );
                },
                onOpenSelectionMenu: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byWidgetPredicate(
        (w) =>
            w is SelectableText &&
            (w.textSpan
                    ?.toPlainText(includeSemanticsLabels: false)
                    .contains('Within the golden') ??
                false),
      );
      expect(finder, findsOneWidget);
      final view = tester.widget<SelectableText>(finder);
      expect(
        view.textSpan!.toPlainText(includeSemanticsLabels: false),
        startsWith(libraryFirstLineIndent),
      );
      final editable = tester.state<EditableTextState>(
        find.descendant(of: finder, matching: find.byType(EditableText)),
      );
      expect(
        editable.widget.controller.text,
        startsWith(libraryFirstLineIndent),
      );
      for (final word in ['Within', 'golden', 'priests']) {
        final start = libraryFirstLineIndent.length + paragraph.indexOf(word);
        final boxes = editable.renderEditable.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + word.length),
        );
        if (word == 'Within') expect(boxes.first.left, greaterThan(10));
        await tester.tapAt(
          editable.renderEditable.localToGlobal(boxes.first.toRect().center),
        );
        await tester.pumpAndSettle();
        expect(selected, word);
      }
      final rows = await tester.runAsync(
        () => setup.db.query(
          'library_document_blocks',
          where: 'source_refcode = ?',
          whereArgs: ['CIS 30.1'],
        ),
      );
      expect(rows, hasLength(1));
      expect(rows!.single['plain_text'], paragraph);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        setup.controller.dispose();
        await setup.db.close();
        await setup.dir.delete(recursive: true);
      });
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
  test('only the four exact curated source hashes indent uncoded prose', () {
    for (final hash in const [
      '34c4451db9ea50b730f229a9b518f01d03690e2acffd8f1b30e9c9e4768b2ab4',
      'a0d3d029a4af166c5658b2be3f8adb35d05741e618229af7f7b17950863b7b22',
      'b034b5debfbe43f1af4b10a78cf0a0fb79dda2c0f78659b70c3a386fd0e66d1a',
      '04bf636652a5dfed105af7ae1df406dbb75d34d0918889c89ee5fbee1c187d10',
    ]) {
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: null,
          sourceHash: hash,
          isParagraph: true,
        ),
        libraryFirstLineIndent,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: null,
          sourceHash: hash,
          isParagraph: false,
        ),
        isEmpty,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: null,
          sourceHash: hash,
          isParagraph: true,
          alignment: 'center',
        ),
        isEmpty,
      );
    }
    for (final hash in [null, '', 'unknown-edition']) {
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: null,
          sourceHash: hash,
          isParagraph: true,
        ),
        isEmpty,
      );
      expect(
        libraryParagraphDisplayIndent(
          referenceCode: 'GC 1.1',
          sourceHash: hash,
          isParagraph: true,
        ),
        libraryFirstLineIndent,
      );
    }
  });
  testWidgets(
    'uncoded curated GC indents visually without shifting tapped source words',
    (tester) async {
      // Verified uncoded GC source owner pg-gc1911-ch001-p0020.
      const paragraph =
          "To these words, Jesus made the solemn and startling reply, “Verily I say unto you, There shall not be left here one stone upon another, that shall not be thrown down.”30 Matt. 24:2, 3.";
      final setup = (await tester.runAsync(() async {
        sqfliteFfiInit();
        final dir = await Directory.systemTemp.createTemp('uncoded_gc_indent_');
        final db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
        await ELibrarySchema.ensure(db);
        final file = File('${dir.path}/book.html');
        await file.writeAsString(
          '<h1>Chapter Two</h1><p data-refcode="">$paragraph</p><p style="text-align:center">A centered poem.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'uncoded-gc-indent',
          source: file,
        );
        final controller = LibraryDocumentController(
          libraryItemId: 'uncoded-gc-indent',
          repository: LibraryDocumentRepository(db),
        );
        await controller.initialize();
        return (dir: dir, db: db, controller: controller);
      }))!;
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: CanonicalLibraryDocumentBody(
                controller: setup.controller,
                sourceHash:
                    '04bf636652a5dfed105af7ae1df406dbb75d34d0918889c89ee5fbee1c187d10',
                autoScrollTarget: CallbackReaderAutoScrollTarget(),
                onVisibleOrderChanged: (_) {},
                textColor: Colors.black,
                onSelectionChanged: (block, selection) {
                  if (!selection.isCollapsed)
                    selected = block.plainText.substring(
                      selection.start,
                      selection.end,
                    );
                },
                onOpenSelectionMenu: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byWidgetPredicate(
        (w) =>
            w is SelectableText &&
            (w.textSpan
                    ?.toPlainText(includeSemanticsLabels: false)
                    .contains('To these words') ??
                false),
      );
      expect(finder, findsOneWidget);
      final view = tester.widget<SelectableText>(finder);
      expect(
        view.textSpan!.toPlainText(includeSemanticsLabels: false),
        startsWith(libraryFirstLineIndent),
      );
      final editable = tester.state<EditableTextState>(
        find.descendant(of: finder, matching: find.byType(EditableText)),
      );
      expect(
        editable.widget.controller.text,
        startsWith(libraryFirstLineIndent),
      );
      for (final word in ['To', 'Jesus', 'thrown']) {
        final start = libraryFirstLineIndent.length + paragraph.indexOf(word);
        final boxes = editable.renderEditable.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + word.length),
        );
        if (word == 'To') expect(boxes.first.left, greaterThan(10));
        await tester.tapAt(
          editable.renderEditable.localToGlobal(boxes.first.toRect().center),
        );
        await tester.pumpAndSettle();
        expect(selected, word);
      }
      final rows = await tester.runAsync(
        () => setup.db.query(
          'library_document_blocks',
          where: 'plain_text = ?',
          whereArgs: [paragraph],
        ),
      );
      expect(rows, hasLength(1));
      expect(rows!.single['plain_text'], paragraph);
      expect(rows.single['source_refcode'] ?? '', isEmpty);
      final centered = tester.widget<SelectableText>(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.textSpan?.toPlainText().contains('A centered poem.') ?? false),
        ),
      );
      expect(
        centered.textSpan!.toPlainText(),
        isNot(startsWith(libraryFirstLineIndent)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        setup.controller.dispose();
        await setup.db.close();
        await setup.dir.delete(recursive: true);
      });
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
