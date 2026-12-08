import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/features/library/data/library_document_canonicalizer.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/features/library/presentation/library_book_cover_page.dart';
import 'package:studybible2/features/library/presentation/library_document_controller.dart';
import 'package:studybible2/features/library/presentation/library_speech_scroll_follower.dart';
import 'package:studybible2/features/library/presentation/reader_tilt_autoscroll_controller.dart';

void main() {
  for (final size in [
    const Size(390, 844),
    const Size(1024, 732),
    const Size(1024, 1366),
  ]) {
    testWidgets(
      'saved text opens directly and cover is an ordinary earlier scroll row at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final setup = (await tester.runAsync(() async {
          sqfliteFfiInit();
          final dir = await Directory.systemTemp.createTemp('inline_cover_');
          final db = await databaseFactoryFfi.openDatabase(
            '${dir.path}/scratch.db',
          );
          await ELibrarySchema.ensure(db);
          final file = File('${dir.path}/book.html');
          await file.writeAsString(
            '<h1>Title page</h1><p>Introduction.</p><h2>Chapter one</h2><p>Saved reading paragraph ${List.filled(150, 'timed words stay in their original paragraph.').join(' ')}</p><p>${List.filled(100, 'Following context lets the spoken word stay centered.').join(' ')}</p>',
          );
          await const LibraryDocumentCanonicalizer().canonicalize(
            db: db,
            libraryItemId: 'book',
            source: file,
          );
          final rows = await db.query(
            'library_document_blocks',
            orderBy: 'display_order',
          );
          final controller = LibraryDocumentController(
            libraryItemId: 'book',
            repository: LibraryDocumentRepository(db),
          );
          await controller.initialize(centerOrder: 3);
          return (dir: dir, db: db, controller: controller, rows: rows);
        }))!;
        final commands = CanonicalLibraryProofCommands();
        final follow = LibrarySpeechFollowHandle();
        Widget reader() => MaterialApp(
          home: Scaffold(
            body: CanonicalLibraryDocumentBody(
              controller: setup.controller,
              autoScrollTarget: CallbackReaderAutoScrollTarget(),
              onVisibleOrderChanged: (_) {},
              textColor: Colors.black,
              initialScrollOrder: 3,
              coverPath: 'assets/library_covers/SC.png',
              coverTitle: 'Test book',
              proofCommands: commands,
              speechFollow: follow,
            ),
          ),
        );
        await tester.pumpWidget(reader());
        await tester.pumpAndSettle();
        final saved = find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.textSpan?.toPlainText().startsWith(
                    'Saved reading paragraph',
                  ) ??
                  false),
        );
        expect(saved, findsOneWidget);
        expect(tester.getTopLeft(saved).dy, inInclusiveRange(-1, size.height));
        expect(find.text('Continue reading'), findsNothing);
        expect(find.text('Read book'), findsNothing);
        expect(
          find.byKey(const ValueKey('canonical-inline-cover')).hitTestable(),
          findsNothing,
        );
        commands.jumpToOrder(-1);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('canonical-inline-cover')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byType(LibraryBookCoverArtwork), findsOneWidget);
        expect(
          find.byType(Navigator),
          findsOneWidget,
          reason: 'The cover must not push a second reader tier.',
        );
        commands.jumpToOrder(3);
        await tester.pumpAndSettle();
        expect(saved, findsOneWidget);
        expect(tester.getTopLeft(saved).dy, inInclusiveRange(-1, size.height));
        final pending = follow.follow(3, .3);
        await tester.pumpAndSettle();
        await pending;
        final editable = tester
            .state<EditableTextState>(
              find.descendant(of: saved, matching: find.byType(EditableText)),
            )
            .renderEditable;
        final offset = (setup.controller.blockAt(3)!.plainText.length * .3)
            .round();
        final caret = editable.getLocalRectForCaret(
          TextPosition(offset: offset),
        );
        expect(
          editable.localToGlobal(caret.center).dy,
          closeTo(size.height / 2, 3),
        );
        expect(
          await tester.runAsync(
            () => setup.db.query(
              'library_document_blocks',
              orderBy: 'display_order',
            ),
          ),
          setup.rows,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          setup.controller.dispose();
          await setup.db.close();
          await setup.dir.delete(recursive: true);
        });
      },
    );
  }
}
