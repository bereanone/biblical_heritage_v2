import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/features/library/data/library_document_canonicalizer.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Database db;
  late File source;
  const canonicalizer = LibraryDocumentCanonicalizer();
  const fixture =
      '<a id="chapter" name="legacy-chapter"></a><h2 id="heading">The Rock</h2>'
      '<p id="body" data-refcode="CIS 271.2">Christ is the corner-stone. '
      '<a href="#footnote702" id="footnote-ref702"><sup>702</sup></a>22</p>'
      '<a id="alternate-note"></a><a id="footnote702" /><a name="named-note" />'
      '<p><a href="#footnote-ref702"><sup>702</sup></a> Ephesians 2:20.</p>';
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('source_anchor_repair_');
    db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
    await ELibrarySchema.ensure(db);
    source = File('${dir.path}/book.html');
    await source.writeAsString(fixture);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<void> importSource() => canonicalizer
      .canonicalize(db: db, libraryItemId: 'cis', source: source)
      .then((_) {});
  Future<void> removeAliases() async {
    for (final row in await db.query('library_document_blocks')) {
      final document = jsonDecode(row['formatted_content'] as String) as Map;
      (document['metadata'] as Map).remove('source_anchor_aliases');
      // Unknown fields must survive a destination-only repair too.
      document['preserved_extension'] = 'reader-private';
      await db.update(
        'library_document_blocks',
        {'formatted_content': jsonEncode(document)},
        where: 'id=?',
        whereArgs: [row['id']],
      );
    }
    await db.update('library_document_conversion', {
      'canonicalizer_version': 44,
    });
  }

  test(
    'empty XHTML anchors resolve both ways and retain all named aliases',
    () async {
      await importSource();
      final repo = LibraryDocumentRepository(db);
      for (final name in ['footnote702', 'named-note', 'alternate-note']) {
        final note = await repo.resolveSourceLink(
          'cis',
          fromHref: 'book.html',
          href: '#$name',
        );
        expect(note?.plainText, '702 Ephesians 2:20.');
        expect(note?.sourceAnchor, 'alternate-note');
      }
      final body = await repo.resolveSourceLink(
        'cis',
        fromHref: 'book.html',
        href: '#footnote-ref702',
      );
      expect(body?.sourceRefcode, 'CIS 271.2');
      // Keep the exact primary anchor selected by the older parser (last attribute).
      final heading = await repo.resolveSourceLink(
        'cis',
        fromHref: 'book.html',
        href: '#chapter',
      );
      expect(heading?.sourceAnchor, 'legacy-chapter');
    },
  );
  test(
    'legacy destination repair preserves every stored locator and content node',
    () async {
      await importSource();
      await removeAliases();
      final before = await db.query(
        'library_document_blocks',
        orderBy: 'display_order',
      );
      final maps = await db.query('library_block_source_map');
      final nav = await db.query('library_document_navigation');
      final conversion = await db.query('library_document_conversion');
      final repo = LibraryDocumentRepository(db);
      expect(
        await repo.resolveSourceLink(
          'cis',
          fromHref: 'book.html',
          href: '#footnote702',
        ),
        isNull,
      );
      expect(
        await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        ),
        3,
      );
      final after = await db.query(
        'library_document_blocks',
        orderBy: 'display_order',
      );
      for (var i = 0; i < before.length; i++) {
        final a = Map<String, Object?>.from(before[i]);
        final b = Map<String, Object?>.from(after[i]);
        for (final row in [a, b]) {
          final document =
              jsonDecode(row.remove('formatted_content') as String) as Map;
          (document['metadata'] as Map).remove('source_anchor_aliases');
          row.remove('content_hash');
          row['preserved_content'] = document;
        }
        expect(b, a);
      }
      expect(await db.query('library_block_source_map'), maps);
      expect(await db.query('library_document_navigation'), nav);
      expect(await db.query('library_document_conversion'), conversion);
      expect(
        (await repo.resolveSourceLink(
          'cis',
          fromHref: 'book.html',
          href: '#footnote702',
        ))?.plainText,
        '702 Ephesians 2:20.',
      );
      expect(
        (await repo.resolveSourceLink(
          'cis',
          fromHref: 'book.html',
          href: '#footnote-ref702',
        ))?.sourceRefcode,
        'CIS 271.2',
      );
      expect(
        await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        ),
        0,
      );
    },
  );
  test(
    'unavailable or different source revision cannot change imported content',
    () async {
      await importSource();
      await removeAliases();
      final before = await db.query('library_document_blocks');
      await source.writeAsString('$fixture<p>Another edition</p>');
      expect(
        await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        ),
        0,
      );
      await source.delete();
      expect(
        await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        ),
        0,
      );
      expect(await db.query('library_document_blocks'), before);
    },
  );
  test(
    'duplicate source paragraphs do not receive guessed anchor destinations',
    () async {
      await source.writeAsString(
        '<a id="one" /><p>Repeated note.</p><a id="two" /><p>Repeated note.</p>',
      );
      await importSource();
      await removeAliases();
      final before = await db.query('library_document_blocks');
      expect(
        await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        ),
        0,
      );
      expect(await db.query('library_document_blocks'), before);
    },
  );
  for (final edition in ['OLD', 'NEW']) {
    final sourcePath = Platform.environment['CIS_NOTES_SOURCE_$edition'];
    if (sourcePath == null) continue;
    test(
      'whole $edition Cross edition resolves every footnote and return after legacy repair',
      () async {
        source = await File(sourcePath).copy('${dir.path}/cross.epub');
        await importSource();
        expect(
          await canonicalizer.repairSourceAnchorAliases(
            db: db,
            libraryItemId: 'cis',
            source: source,
          ),
          0,
        );
        final sourceArchive = ZipDecoder().decodeBytes(
          await source.readAsBytes(),
        );
        final noteIds = <String>{};
        for (final file in sourceArchive.files.where(
          (f) => f.name.endsWith('/footnotes.xhtml'),
        )) {
          final html = utf8.decode(file.content as List<int>);
          noteIds.addAll(
            RegExp(
              r'''id=["'](footnote\d+)["']''',
            ).allMatches(html).map((m) => m.group(1)!),
          );
        }
        expect(noteIds.length, 17);
        final allRows = await db.query(
          'library_document_blocks',
          orderBy: 'display_order',
        );
        for (final row in allRows) {
          final document =
              jsonDecode(row['formatted_content'] as String) as Map;
          final metadata = document['metadata'] as Map;
          final aliases = metadata['source_anchor_aliases'];
          if (aliases is List) {
            final remaining = aliases
                .where((a) => !noteIds.contains(a))
                .toList();
            if (remaining.isEmpty) {
              metadata.remove('source_anchor_aliases');
            } else {
              metadata['source_anchor_aliases'] = remaining;
            }
            await db.update(
              'library_document_blocks',
              {'formatted_content': jsonEncode(document)},
              where: 'id=?',
              whereArgs: [row['id']],
            );
          }
        }
        await db.update('library_document_conversion', {
          'canonicalizer_version': 44,
        });
        final before = await db.query(
          'library_document_blocks',
          orderBy: 'display_order',
        );
        final repaired = await canonicalizer.repairSourceAnchorAliases(
          db: db,
          libraryItemId: 'cis',
          source: source,
        );
        final archive = sourceArchive;
        final repo = LibraryDocumentRepository(db);
        var forward = 0,
            backward = 0,
            sourceNoteAnchors = 0,
            sourceReturnAnchors = 0;
        for (final file in archive.files.where(
          (f) => f.name.endsWith('.xhtml'),
        )) {
          final html = utf8.decode(file.content as List<int>);
          for (final marker in RegExp(
            r'''id=["'](footnote(?:-ref)?\d+)["']''',
          ).allMatches(html)) {
            final name = marker.group(1)!;
            expect(
              await repo.resolveSourceLink(
                'cis',
                fromHref: file.name,
                href: '#$name',
              ),
              isNotNull,
              reason: 'Source destination ${file.name}#$name',
            );
            if (name.startsWith('footnote-ref')) {
              sourceReturnAnchors++;
            } else {
              sourceNoteAnchors++;
            }
          }
          for (final match in RegExp(
            r'''href=["']([^"']*#footnote(?:-ref)?\d+)["']''',
          ).allMatches(html)) {
            final link = match.group(1)!;
            final destination = await repo.resolveSourceLink(
              'cis',
              fromHref: file.name,
              href: link,
            );
            expect(destination, isNotNull, reason: '${file.name}: $link');
            if (link.contains('#footnote-ref')) {
              backward++;
            } else {
              forward++;
            }
          }
        }
        expect(forward, 17);
        expect(backward, 17);
        final after = await db.query(
          'library_document_blocks',
          orderBy: 'display_order',
        );
        expect(after.length, allRows.length);
        for (var i = 0; i < before.length; i++) {
          for (final column in [
            'id',
            'plain_text',
            'source_refcode',
            'source_href',
            'source_anchor',
            'display_order',
          ]) {
            expect(
              after[i][column],
              before[i][column],
              reason: '$edition $i $column',
            );
          }
          final oldContent = LibraryFormattedContent.fromJson(
            before[i]['formatted_content'] as String,
          );
          final newContent = LibraryFormattedContent.fromJson(
            after[i]['formatted_content'] as String,
          );
          expect(newContent.nodes, oldContent.nodes);
        }
        expect(repaired, 17);
        expect(sourceNoteAnchors, 1065);
        expect(sourceReturnAnchors, 1065);
        final report = {
          'edition': edition,
          'all_source_note_destinations': sourceNoteAnchors,
          'all_source_return_destinations': sourceReturnAnchors,
          'blocks': after.length,
          'repaired_blocks': repaired,
          'forward_links': forward,
          'return_links': backward,
          'text_and_locator_preservation': true,
        };
        print(jsonEncode(report));
        final reportDir = Platform.environment['CIS_NOTES_REPORT_DIR'];
        if (reportDir != null)
          await File(
            '$reportDir/whole-book-$edition.json',
          ).writeAsString(jsonEncode(report));
      },
    );
  }
}
