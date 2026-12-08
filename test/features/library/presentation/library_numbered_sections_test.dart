import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';
import 'package:studybible2/features/library/data/library_navigation_companion.dart';
import 'package:studybible2/features/library/data/library_reader_cover_profile.dart';
import 'package:studybible2/features/library/data/library_numbered_sections.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/features/library/presentation/library_section_divider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the grayscale listening edition retains the original Contents', () {
    expect(
      libraryNavigationCompanion(ppGrayscaleListeningSourceHash),
      same(libraryNavigationCompanion(ppSectionSourceHash)),
    );
    for (final section in ppNumberedSections) {
      expect(
        libraryNumberedSection(
          sourceHash: ppGrayscaleListeningSourceHash,
          anchor: section.anchor,
          text: section.sourceTitle,
        ),
        same(section),
      );
    }
    expect(libraryNavigationCompanion('unrecognized-edition'), isEmpty);
  });

  test('all eight printed sections own their original chapter ranges', () {
    final nav = libraryNavigationCompanion(ppSectionSourceHash);
    const starts = [1, 5, 11, 22, 30, 44, 53, 59];
    const ends = [4, 10, 21, 29, 43, 52, 58, 73];
    for (final section in ppNumberedSections) {
      final node = nav.singleWhere((n) => n.id == 'section-${section.number}');
      expect(node.label, section.label);
      final children = nav
          .where((n) => n.parentId == node.id && n.isChapter)
          .toList();
      expect(
        children.first.id,
        'chap${starts[section.number - 1].toString().padLeft(2, '0')}',
      );
      expect(
        children.last.id,
        'chap${ends[section.number - 1].toString().padLeft(2, '0')}',
      );
      expect(
        children.length,
        ends[section.number - 1] - starts[section.number - 1] + 1,
      );
      expect(
        libraryNumberedSection(
          sourceHash: ppSectionSourceHash,
          anchor: section.anchor,
          text: section.sourceTitle,
        ),
        same(section),
      );
      expect(
        libraryNumberedSection(
          sourceHash: 'another-edition',
          anchor: section.anchor,
          text: section.sourceTitle,
        ),
        isNull,
      );
      expect(
        libraryNumberedSection(
          sourceHash: ppSectionSourceHash,
          anchor: section.anchor,
          text: 'Unrelated heading',
        ),
        isNull,
      );
      for (final quote in section.epigraphs) {
        expect(
          librarySectionEpigraph(
            sourceHash: ppSectionSourceHash,
            href: section.href,
            text: quote,
          ),
          isTrue,
        );
        expect(
          librarySectionEpigraph(
            sourceHash: 'another-edition',
            href: section.href,
            text: quote,
          ),
          isFalse,
        );
      }
    }
  });

  test(
    'section and epigraph positions do not retain the previous chapter label',
    () async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(db.close);
      await ELibrarySchema.ensure(db);
      await db.insert('library_document_conversion', {
        'library_item_id': 'pp',
        'canonicalizer_version': 1,
        'source_hash': ppSectionSourceHash,
        'status': 'complete',
      });
      for (final entry in [
        ('old', 'old.xhtml'),
        ('new', ppNumberedSections[1].href),
      ]) {
        await db.insert('library_document_sections', {
          'id': entry.$1,
          'library_item_id': 'pp',
          'display_order': entry.$1 == 'old' ? 0 : 1,
          'title': 'Chapter 4',
          'source_href': entry.$2,
        });
      }
      Future<void> block(
        int order,
        String section,
        String anchor,
        String text,
        bool heading,
      ) => db
          .insert('library_document_blocks', {
            'id': 'b$order',
            'library_item_id': 'pp',
            'section_id': section,
            'display_order': order,
            'block_type': heading ? 'heading' : 'paragraph',
            'plain_text': text,
            'content_hash': 'preserved-$order',
            'source_href': section == 'old'
                ? 'old.xhtml'
                : ppNumberedSections[1].href,
            'source_anchor': anchor,
            'formatted_content': heading && anchor.startsWith('chap')
                ? '{"version":1,"metadata":{"heading_role":"chapter"},"nodes":[]}'
                : '{"version":1,"nodes":[]}',
          })
          .then((_) {});
      await block(432, 'old', 'chap04', 'THE PLAN OF REDEMPTION—4', true);
      await block(433, 'new', 'sect2', 'APOSTASY', true);
      await block(
        434,
        'new',
        'quote',
        'There were giants in the earth in those days.',
        false,
      );
      await block(436, 'new', 'chap05', 'CAIN AND ABEL TESTED—5', true);
      final repo = LibraryDocumentRepository(db);
      expect(
        canonicalVisibleReaderSubtitle(await repo.resolveLocation('pp', 432)),
        'THE PLAN OF REDEMPTION—4',
      );
      expect(
        canonicalVisibleReaderSubtitle(await repo.resolveLocation('pp', 433)),
        'Section II — Apostasy',
      );
      expect(
        canonicalVisibleReaderSubtitle(await repo.resolveLocation('pp', 434)),
        'Section II — Apostasy',
      );
      expect(
        canonicalVisibleReaderSubtitle(await repo.resolveLocation('pp', 436)),
        'CAIN AND ABEL TESTED—5',
      );
      expect(
        (await db.query(
          'library_document_blocks',
          where: 'id = ?',
          whereArgs: ['b433'],
        )).single['plain_text'],
        'APOSTASY',
      );
    },
  );

  testWidgets('section number is separate from selectable source heading', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LibrarySectionDivider(
            section: ppNumberedSections[1],
            color: Colors.black,
            fontScale: 1.3,
            child: const SelectableText(
              'APOSTASY',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
    expect(find.text('SECTION II'), findsOneWidget);
    expect(find.text('APOSTASY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
