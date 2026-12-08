import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_file_import.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('journal-import-test-');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('opens rich HTML and uses a case-insensitive filename title', () async {
    final file = File('${directory.path}/Sermon.HTM');
    await file.writeAsString('<p><strong>Keep this</strong></p>');
    await checkJournalImportSize(file, 'Sermon.HTM', isWord: false);
    final note = await decodeJournalImportFile(
      file,
      'Sermon.HTM',
      isWord: false,
    );
    expect(note.title, 'Sermon');
    expect(note.html, contains('<strong>Keep this</strong>'));
  });

  test('opens a Journal snapshot and honors its title', () async {
    final original = JournalDocumentFile(
      title: 'Saved title',
      html: '<p>Saved body</p>',
      links: [],
      annotations: [],
    );
    final file = File('${directory.path}/Different.journal');
    await file.writeAsString(original.encode());
    await checkJournalImportSize(file, 'Different.journal', isWord: false);
    final note = await decodeJournalImportFile(
      file,
      'Different.journal',
      isWord: false,
    );
    expect(note.title, 'Saved title');
    expect(note.html, contains('Saved body'));
  });

  test('opens the Word bytes supplied by the native picker', () async {
    final bytes = await JournalWordFile.encode(
      JournalDocumentFile(
        title: 'Word title',
        html: '<p>Word body</p>',
        links: [],
        annotations: [],
      ),
    );
    final file = File('${directory.path}/Word.docx');
    await checkJournalImportSize(
      file,
      'Word.docx',
      isWord: true,
      wordBytes: bytes,
    );
    final note = await decodeJournalImportFile(
      file,
      'Word.docx',
      isWord: true,
      wordBytes: bytes,
    );
    expect(note.html, contains('Word body'));
    expect(await file.exists(), isFalse);
  });

  test('rejects oversized snapshots before decoding', () async {
    final file = File('${directory.path}/Large.journal');
    await expectLater(
      checkJournalImportSize(
        file,
        'Large.journal',
        isWord: false,
        wordBytes: Uint8List(JournalDocumentFile.maxBytes + 1),
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
