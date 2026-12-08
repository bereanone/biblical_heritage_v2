import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/core/database/user_v2_schema.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/library/data/library_study_tags.dart';
import 'package:studybible2/features/reader/data/bible_markup_repository.dart';
import 'package:studybible2/features/reader/presentation/viewer_passage_models.dart';
import 'package:studybible2/features/reader/presentation/viewer_verse_line.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'saved Bible and eLibrary tags use their locations and ignore trash',
    () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(db.close);
      final library = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
      );
      addTearDown(library.close);
      await UserV2Schema.ensure(db, deviceId: 'test-device');
      await ELibrarySchema.ensure(library);

      Future<void> addTag(
        String name, {
        int book = 0,
        int verse = 0,
        Map<String, Object?>? metadata,
        bool trash = false,
      }) => db.insert('hash_tags', {
        'user_id': 1,
        'tag': name,
        'verse_ref': name,
        'book_number': book,
        'chapter_number': book == 0 ? 0 : 1,
        'verse_number': verse,
        'created_at': 1,
        if (metadata != null) 'note_format_json': jsonEncode(metadata),
        if (trash) 'trashed_at_utc': '2026-11-16',
      });

      await addTag('#Gospel', book: 48, verse: 11);
      await addTag('#Old tag', book: 48, verse: 11, trash: true);
      expect(
        await BibleMarkupRepository(
          database: db,
        ).loadStudyTagsForVerse(48, 1, 11),
        ['Gospel'],
      );

      await library.insert('library_block_source_map', {
        'library_item_id': 'steps',
        'block_id': 'canonical-5',
        'source_href': 'Text/faith.xhtml',
        'legacy_block_index': 5,
        'legacy_paragraph_index': 4,
      });
      final epub = {
        'kind': 'elibrary_note',
        'source_library_item_id': 'steps',
        'source_href': 'Text/faith.xhtml',
        'selection_start_block_index': 4,
        'selection_end_block_index': 6,
      };
      await addTag('#Grace', metadata: epub);
      await addTag('#Deleted', metadata: epub, trash: true);
      await addTag(
        '#Wrong book',
        metadata: {...epub, 'source_library_item_id': 'another-edition'},
      );
      await addTag(
        '#Faith',
        metadata: {
          'kind': 'elibrary_note',
          'source_library_item_id': 'steps',
          'stable_ref': 'elibrary-canonical-range:steps:canonical-5:hash:0:12',
        },
      );
      final tags = await loadLibraryStudyTags(
        'steps',
        tagDatabase: db,
        libraryDatabase: library,
      );
      expect(tags.namesAt('canonical:canonical-5').toSet(), {'Faith', 'Grace'});
      expect(
        tags.namesAt(libraryStudyBlockKey('Text/faith.xhtml', 4)).toSet(),
        {'Grace'},
      );
      expect(
        tags.namesAt(libraryStudyBlockKey('Text/faith.xhtml', 5)).toSet(),
        {'Faith', 'Grace'},
      );
      expect(
        tags.namesAt(libraryStudyBlockKey('Text/faith.xhtml', 7)),
        isEmpty,
      );
    },
  );

  test(
    'Journal lists only notes still linked to a live study location',
    () async {
      final repository = JournalRepository(databasePath: inMemoryDatabasePath);
      addTearDown(() async => (await repository.database).close());
      final verse = JournalContext.verse(48, 1, 12, 'Galatians 1:12');
      final excerpt = JournalContext.library(
        'steps',
        'canonical:123',
        'SC 43.2',
      );
      final note = await repository.create(
        title: 'Study',
        links: [verse, excerpt],
      );
      expect(await repository.activeStudyLocations('verse:'), {verse.key});
      expect(
        await repository.activeStudyLocations(
          JournalContext.libraryPrefix('steps'),
        ),
        {excerpt.key},
      );
      await repository.moveToTrash(note.id);
      expect(await repository.activeStudyLocations('verse:'), isEmpty);
      await repository.restoreFromTrash(note.id);
      expect(await repository.list(contextKey: excerpt.key), hasLength(1));
      await repository.unlink(note.id, verse.key);
      expect(await repository.activeStudyLocations('verse:'), isEmpty);
    },
  );

  testWidgets('the verse number and study marker have distinct actions', (
    tester,
  ) async {
    var references = 0;
    var notes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: ViewerVerseLine(
            line: const VerseLine(
                blockId: 1,
              bookNumber: 48,
              chapter: 1,
              verse: 12,
              html: '',
              text: 'Galatians study verse',
            ),
            style: const TextStyle(fontSize: 18),
            isSelected: false,
            onTap: () {},
            onVerseNumberTap: () => references++,
            onOpenStudyNotes: () => notes++,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Study notes and tags'));
    expect(notes, 1);
    expect(references, 0);
    await tester.tap(find.text('12'));
    expect(references, 1);
    expect(notes, 1);
  });
}
