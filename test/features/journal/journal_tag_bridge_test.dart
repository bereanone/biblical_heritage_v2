import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as raster;
import 'package:studybible2/features/journal/data/journal_document_export.dart';
import 'package:studybible2/features/journal/data/journal_tag_bridge.dart';
import 'package:studybible2/features/pdf/pdf_tag_send.dart';
import 'package:studybible2/features/reader/presentation/tag_quick_apply_helper.dart';

Uint8List _png() => raster.encodePng(
  raster.Image(width: 40, height: 30)..clear(raster.ColorRgb8(200, 40, 40)),
);

class _FakeTags implements HashTagRepository {
  final notes = <String>[];
  final formats = <String?>[];
  final media = <String>[];
  final rolledBack = <int>[];
  bool failMedia = false;

  @override
  Future<int> insertNoteItem({
    required String tag,
    required String noteText,
    String? referenceCode,
    String? category,
    String? noteFormatJson,
    bool allowBlank = false,
    HashTagEntry? after,
  }) async {
    notes.add('$tag|$noteText');
    formats.add(noteFormatJson);
    return 7;
  }

  @override
  Future<void> addMediaAttachment({
    required int entryId,
    bool normalized = false,
    required String relativePath,
    required String mimeType,
    required int fileSize,
    required String fileHash,
    String? caption,
    int sortOrder = 0,
  }) async {
    if (failMedia) throw StateError('disk full');
    media.add('$entryId|$relativePath|$mimeType|$fileSize');
  }

  @override
  Future<void> hardDeleteInsertedEntryForRollback(int id) async =>
      rolledBack.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('journal_tag_'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('tag pictures are embedded, and a missing one is marked', () async {
    final picture = File('${temp.path}/photo.png')..writeAsBytesSync(_png());
    final result = await journalEmbedTagPictures(
      '<p>Notes</p><img data-tag-media="${picture.path}" alt="Map">'
      '<img data-tag-media="${temp.path}/gone.png" alt="Lost">',
    );
    expect(result.embedded, 1);
    expect(result.missing, 1);
    expect(result.html, contains('src="data:image/'));
    expect(result.html, contains('[Image: Lost]'));
    expect(result.html, isNot(contains('data-tag-media')));
  });

  test('embedded tag pictures are saved into Word documents', () async {
    final picture = File('${temp.path}/photo.png')..writeAsBytesSync(_png());
    final page = await journalEmbedTagPictures(
      '<p>Notes</p><img data-tag-media="${picture.path}" alt="Map">',
    );
    final bytes = await JournalExportFormat.word.render(
      page.html,
      title: 'Notes',
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(
      archive.files.any((file) => file.name.startsWith('word/media/')),
      isTrue,
    );
  });

  test('sending a page adds a note with its pictures attached', () async {
    final tags = _FakeTags();
    final sent = await journalSendToTag(
      repository: tags,
      tag: 'grace',
      html: (await journalEmbedTagPictures(
        '<p>Saved by grace.</p><img data-tag-media="'
        '${(File('${temp.path}/a.png')..writeAsBytesSync(_png())).path}">',
      )).html,
      title: 'Sermon notes',
      mediaRoot: temp.path,
    );
    expect(sent.pictures, 1);
    expect(tags.notes.single, 'grace|Saved by grace.');
    expect(tags.formats.single, contains('"user_title":"Sermon notes"'));
    final parts = tags.media.single.split('|');
    expect(parts[1], startsWith('Media/tag_content/content_'));
    expect(File('${temp.path}/${parts[1]}').existsSync(), isTrue);
  });

  test('a failed picture removes the half-added note and its files', () async {
    final tags = _FakeTags()..failMedia = true;
    final page = await journalEmbedTagPictures(
      '<p>Text</p><img data-tag-media="'
      '${(File('${temp.path}/a.png')..writeAsBytesSync(_png())).path}">',
    );
    await expectLater(
      journalSendToTag(
        repository: tags,
        tag: 'grace',
        html: page.html,
        mediaRoot: temp.path,
      ),
      throwsStateError,
    );
    expect(tags.rolledBack, [7]);
    expect(Directory('${temp.path}/Media/tag_content').listSync(), isEmpty);
  });

  test('an entry over the size limits is refused', () async {
    await expectLater(
      journalSendToTag(
        repository: _FakeTags(),
        tag: 'grace',
        html: '<p>${'word ' * 1000}</p>',
        mediaRoot: temp.path,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('holds up to 4000'),
        ),
      ),
    );
  });

  test('an empty selection is refused', () async {
    await expectLater(
      journalSendToTag(
        repository: _FakeTags(),
        tag: 'grace',
        html: '<p> </p>',
        mediaRoot: temp.path,
      ),
      throwsFormatException,
    );
  });

  test('PDF quotes keep their citation line and are escaped', () {
    expect(
      pdfQuoteHtml('A < B & C\n— Book, p. 4'),
      '<p>A &lt; B &amp; C<br>— Book, p. 4</p>',
    );
  });
}
