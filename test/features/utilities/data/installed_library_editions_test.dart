import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/features/utilities/data/installed_library_editions.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late InstalledLibraryEditions editions;
  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await ELibrarySchema.ensure(db);
    editions = InstalledLibraryEditions(db);
  });
  tearDown(() => db.close());

  Future<void> addBook(
    String id, {
    String? code,
    String format = 'epub',
    String type = 'official_download',
    String path = 'Research/ManagedBundles/accepted/en_SC.epub',
    int size = 0,
    String? hash,
    String? deletedAt,
  }) async {
    await db.insert('library_items', {
      'id': id,
      'title': 'Same display title',
      'file_name': p.basename(path),
      'relative_path': path,
      'file_format': format,
      'file_size': size,
      'file_hash': hash,
      'source_work_id': code,
      'source_type': type,
      'device_id': 'test',
      'created_at': '2026',
      'updated_at': '2026',
      'deleted_at': deletedAt,
    });
  }

  test(
    'matching official EPUB follows its existing path and ignores other copies',
    () async {
      final root = await Directory.systemTemp.createTemp('installed-editions');
      addTearDown(() => root.delete(recursive: true));
      const accepted = 'Research/ManagedBundles/accepted/en_SC.epub';
      final file = File(p.join(root.path, accepted));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
      await addBook(
        'accepted',
        code: 'SC',
        size: 3,
        hash: sha256.convert([1, 2, 3]).toString(),
      );
      await addBook('wrong-author', code: 'PP', size: 3, type: 'user_import');
      await addBook('other-format', code: 'PK', size: 3, format: 'pdf');
      await addBook('deleted', code: 'GC', size: 3, deletedAt: '2026');
      await addBook('missing', code: 'DA', size: 100);
      await addBook('stale-fingerprint', code: 'EW', size: 3, hash: 'wrong');

      final found = await editions.egwEpubs(root.path);
      expect(found.keys, ['SC']);
      expect(found['SC']?.path, accepted);
      expect(await file.readAsBytes(), [1, 2, 3]);
    },
  );

  test(
    'Pioneer requires the curated edition and readable local text',
    () async {
      const curatedId = 'library_item_research_pioneer_uriah_smith_DAR_US';
      const source = 'adventist-pioneer-authors-uriah-smith';
      await addBook(curatedId, type: 'egw_html_capture', format: 'html');

      Future<bool> has(String code, [String identifier = source]) =>
          editions.hasCuratedPioneerEdition(
            authorIdentifier: identifier,
            editionCode: code,
          );

      expect(await has('DAR'), isFalse);
      await db.insert('library_text_blocks', {
        'epub_href': 'chapter-1',
        'library_item_id': curatedId,
        'spine_index': 0,
        'paragraph_index': 0,
        'plain_text': 'A readable curated passage.',
        'created_at': '2026',
        'updated_at': '2026',
      });
      expect(await has('DAR'), isTrue);
      expect(await has('DAR1909'), isFalse);
      expect(await has('DAR', 'another-author'), isFalse);
    },
  );
}
