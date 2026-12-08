import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_backup.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_image.dart';
import 'package:studybible2/features/journal/data/journal_image_library.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late JournalRepository repository;
  late JournalImageLibrary library;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('journal-image-library-');
    repository = JournalRepository(
      databasePath: '${directory.path}/journal.sqlite',
    );
    library = JournalImageLibrary(repository: repository);
  });
  tearDown(() async {
    await (await repository.database).close();
    await directory.delete(recursive: true);
  });

  test(
    'bundled Daniel 2 seed keeps provenance and embeds into a portable Word note',
    () async {
      final seed = (await library.included()).singleWhere(
        (item) => item.id == 'daniel-02-image-photorealistic-v1',
      );
      expect(seed.included, isTrue);
      expect(seed.source, contains('AI-generated'));
      expect(seed.matches('DANIEL kingdoms'), isTrue);
      expect(seed.matches('Revelation'), isFalse);
      final data = await library.insertion(seed);
      expect(data['alt'], seed.title);
      expect(data['caption'], contains('Daniel 2:31–33'));
      expect(readJournalImage(data['src'] as String), isNotNull);
      expect(
        (await library.insertion(seed, caption: false)).containsKey('caption'),
        isFalse,
      );
      final note = JournalDocumentFile(
        title: 'Daniel study',
        html:
            '<p>Before <img src="${data['src']}" alt="Daniel 2" width="163" data-journal-anchor="2 120 240"> after.</p>',
        links: [],
        annotations: [],
      );
      final word = await JournalWordFile.encode(note);
      expect(
        ZipDecoder()
            .decodeBytes(word)
            .files
            .where((file) => file.name.startsWith('word/media/')),
        hasLength(1),
      );
      final reopened = html.parseFragment(
        (await JournalWordFile.decode(word, filenameTitle: 'Daniel')).html,
      );
      final picture = reopened.querySelector('img')!;
      expect(picture.attributes['src'] == data['src'], isTrue);
      expect(picture.attributes['alt'], 'Daniel 2');
      expect(picture.attributes['width'], '163');
      expect(picture.attributes['data-journal-anchor'], '2 120 240');
      expect(reopened.text, 'Before  after.');
      const review = String.fromEnvironment('JOURNAL_LIBRARY_REVIEW');
      if (review.isNotEmpty) {
        final printable = journalDocumentHtml(
          JournalDocument(
            id: 'daniel-image-review',
            title: 'Daniel 2 — Journal image review',
            html:
                '<p><img src="${data['src']}" alt="Daniel 2" width="320"></p><p>${data['caption']}</p>',
            revision: 1,
            updated: 0,
          ),
          const [],
        );
        await File('$review/daniel-journal.html').writeAsString(printable);
        await File('$review/daniel-journal.docx').writeAsBytes(word);
      }
      await expectLater(library.updateDetails(seed), throwsStateError);
    },
  );

  test(
    'the compact Daniel illustrations load and insert into the Journal',
    () async {
      final included = await library.included();
      const expected = {
        'daniel-02-image-photorealistic-v1',
        'daniel-04-great-tree',
        'daniel-07-winged-lion',
        'daniel-07-bear',
        'daniel-07-leopard',
        'daniel-07-ten-horned-beast',
        'daniel-07-speaking-horn',
        'daniel-08-ram',
        'daniel-08-one-horned-goat',
        'daniel-08-four-horned-goat',
        'daniel-08-little-horn',
      };
      expect(included.map((item) => item.id), unorderedEquals(expected));
      var totalBytes = 0;
      for (final item in included) {
        final bytes = await library.bytes(item);
        expect(bytes.take(3), [0xff, 0xd8, 0xff], reason: item.title);
        totalBytes += bytes.length;
        final data = await library.insertion(item);
        expect(data['alt'], item.title);
        expect(data['caption'], contains(item.scripture));
        final picture = readJournalImage(data['src'] as String)!;
        expect(picture.extension, 'jpeg');
        expect(picture.bytes, orderedEquals(bytes), reason: item.title);
        expect({picture.width, picture.height}, {1024, 1536});
      }
      expect(totalBytes, lessThan(4 * 1024 * 1024));
    },
  );

  test(
    'My Images deduplicates originals, retains details, reopens, and survives backup restore',
    () async {
      final original = await File(
        'test/fixtures/journal/daniel_2_image.png',
      ).readAsBytes();
      final item = await library.importImage(original, 'Daniel.png');
      expect(item.included, isFalse);
      final edited = item.withDetails(
        title: 'My Daniel study',
        caption: 'Five materials',
        scripture: 'Daniel 2:32',
        tags: 'kingdoms, prophecy',
      );
      await library.updateDetails(edited);
      expect(
        (await library.importImage(original, 'Other name.png')).title,
        edited.title,
      );
      expect(await library.personal(), hasLength(1));
      final savedBytes = await library.bytes(edited);
      expect(savedBytes.length, lessThanOrEqualTo(journalImageMaxBytes));
      final note = await repository.create(
        title: 'Keep this note',
        html: '<p>Original text</p>',
      );
      final backup = File('${directory.path}/backup.sqlite');
      expect(
        await JournalBackup.snapshot(backup, repository: repository),
        isTrue,
      );
      await JournalBackup.prepareRestore(backup);
      final restored = JournalRepository(databasePath: backup.path);
      try {
        final restoredLibrary = JournalImageLibrary(repository: restored);
        final restoredImage = (await restoredLibrary.personal()).single;
        expect(restoredImage.title, edited.title);
        expect(restoredImage.matches('five prophecy 2:32'), isTrue);
        expect(await restoredLibrary.bytes(restoredImage), savedBytes);
        expect((await restored.get(note.id)).html, '<p>Original text</p>');
      } finally {
        await (await restored.database).close();
      }
      await (await repository.database).close();
      repository = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect(
        (await JournalImageLibrary(
          repository: repository,
        ).personal()).single.caption,
        'Five materials',
      );
      expect(
        await File('test/fixtures/journal/daniel_2_image.png').readAsBytes(),
        original,
      );
    },
  );

  test(
    'version 7 upgrade adds the library without changing documents or layout',
    () async {
      final note = await repository.create(
        title: 'Existing',
        html: '<p>Saved words</p>',
      );
      await repository.saveLayout({'active': note.id});
      final db = await repository.database;
      await db.execute('DROP TABLE image_library');
      // Recreate the actual version 7 schema, before pinning was introduced.
      await db.execute('ALTER TABLE documents DROP COLUMN pinned');
      await db.execute('PRAGMA user_version = 7');
      await db.close();
      repository = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect((await repository.get(note.id)).html, note.html);
      expect((await repository.layout())['active'], note.id);
      expect(
        await JournalImageLibrary(repository: repository).personal(),
        isEmpty,
      );
      expect(
        (await (await repository.database).rawQuery(
          'PRAGMA user_version',
        )).single.values.single,
        JournalRepository.schemaVersion,
      );
    },
  );
}
