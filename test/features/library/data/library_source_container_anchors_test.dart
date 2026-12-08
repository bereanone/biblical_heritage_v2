import 'dart:convert';
import 'dart:io';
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
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('container_anchors_');
    db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
    await ELibrarySchema.ensure(db);
    source = File('${dir.path}/book.html');
    await File('${dir.path}/plate.png').writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a1ioAAAAASUVORK5CYII=',
      ),
    );
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<LibraryDocumentBlock?> target(String fragment) =>
      LibraryDocumentRepository(
        db,
      ).resolveSourceLink('pp', fromHref: 'book.html', href: '#$fragment');
  test(
    'figure wrappers name their first image without replacing image identity',
    () async {
      await source.writeAsString(
        '<div id="outside"><figure id="plate"><img id="original-image" src="plate.png" alt="Historical plate" /><p id="caption">Printed caption.</p></figure><p id="body" data-refcode="PP 33.1">Author text.</p></div>',
      );
      await const LibraryDocumentCanonicalizer().canonicalize(
        db: db,
        libraryItemId: 'pp',
        source: source,
      );
      final image = await target('original-image');
      expect(image?.blockType, LibraryDocumentBlockType.image);
      expect((await target('plate'))?.id, image?.id);
      expect((await target('outside'))?.id, image?.id);
      expect(image?.sourceAnchor, 'original-image');
      expect((await target('caption'))?.plainText, 'Printed caption.');
      expect((await target('body'))?.sourceRefcode, 'PP 33.1');
    },
  );
  test(
    'empty index anchors reach the following entry without introducing prose',
    () async {
      await source.writeAsString(
        '<ul><li><a id="index-nadab" /></li><li id="nadab">Nadab and Abihu, early training.</li><li><a name="index-next"></a></li><li id="next">Next entry.</li></ul>',
      );
      await const LibraryDocumentCanonicalizer().canonicalize(
        db: db,
        libraryItemId: 'pp',
        source: source,
      );
      expect((await target('index-nadab'))?.id, (await target('nadab'))?.id);
      expect((await target('index-next'))?.id, (await target('next'))?.id);
      final rows = await db.query('library_document_blocks');
      expect(rows.length, 2);
      expect(rows.map((r) => r['plain_text']), [
        'Nadab and Abihu, early training.',
        'Next entry.',
      ]);
    },
  );
  test(
    'adjacent and nested containers keep separate first-descendant destinations',
    () async {
      await source.writeAsString(
        '<section id="first"><div id="inner"><p id="one">First paragraph.</p></div><p id="two">Second paragraph.</p></section><section id="second"><p id="three">Third paragraph.</p></section>',
      );
      await const LibraryDocumentCanonicalizer().canonicalize(
        db: db,
        libraryItemId: 'pp',
        source: source,
      );
      expect((await target('first'))?.id, (await target('one'))?.id);
      expect((await target('inner'))?.id, (await target('one'))?.id);
      expect((await target('second'))?.id, (await target('three'))?.id);
      expect((await target('two'))?.sourceAnchor, 'two');
    },
  );
}
