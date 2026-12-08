import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_document_export.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_page_setup.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';
import 'package:studybible2/features/journal/data/journal_word_compatibility.dart';
import 'package:studybible2/features/journal/presentation/journal_word_import_dialog.dart';
import 'package:studybible2/features/journal/presentation/journal_incoming_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Word conversion report names detected review and layout features', () {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string('word/document.xml', '''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body><w:p><w:pPr><w:pStyle w:val="MyStyle"/></w:pPr>
<w:bookmarkStart w:id="1" w:name="StudyPoint"/><w:ins w:id="2"><w:r><w:t>New</w:t></w:r></w:ins>
<w:r><w:instrText>REF StudyPoint</w:instrText></w:r><w:commentReference w:id="3"/>
<w:txbxContent><w:p/></w:txbxContent></w:p>
<w:sectPr/><w:sectPr><w:cols w:num="2"/></w:sectPr></w:body></w:document>'''),
      )
      ..addFile(ArchiveFile.string('word/comments.xml', '<comments/>'))
      ..addFile(
        ArchiveFile.string('word/styles.xml', '''
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:style w:styleId="MyStyle" w:customStyle="1"/></w:styles>'''),
      )
      ..addFile(ArchiveFile.string('word/charts/chart1.xml', '<chart/>'));
    final report = JournalWordCompatibility.inspect(
      Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
    );
    expect(report.detected, contains('Comments and their anchors'));
    expect(report.detected, contains('Tracked additions, deletions, or moves'));
    expect(report.detected, contains('Multiple section layouts'));
    expect(report.detected, contains('Multi-column text'));
    expect(report.detected, contains('Named bookmarks'));
    expect(report.detected, contains('Word text boxes'));
    expect(
      report.detected,
      contains('Cross-references, numbered fields, or citations'),
    );
    expect(report.detected, contains('Charts or embedded objects'));
    expect(report.detected, contains('Document-specific Word styles'));
  });

  test('a changed Word header never reopens stale Journal metadata', () async {
    final original = await JournalWordFile.encode(
      const JournalDocumentFile(
        title: 'Study',
        html: '<p>Body</p>',
        links: [],
        annotations: [],
        pageSetup: JournalPageSetup(headerHtml: '<p>Original header</p>'),
      ),
    );
    final unchanged = await JournalWordFile.decodeWithConversion(
      original,
      filenameTitle: 'Study',
    );
    expect(unchanged.converted, isFalse);

    final archive = ZipDecoder().decodeBytes(original);
    final header = archive.findFile('word/header1.xml')!;
    final changed = utf8
        .decode(header.content)
        .replaceFirst('Original header', 'Edited header');
    expect(changed, isNot(utf8.decode(header.content)));
    archive.removeFile(header);
    archive.addFile(ArchiveFile.string(header.name, changed));
    final imported = await JournalWordFile.decodeWithConversion(
      ZipEncoder().encodeBytes(archive),
      filenameTitle: 'Study',
    );
    expect(imported.converted, isTrue);
    expect(imported.document.html, contains('Body'));
    expect(imported.document.pageSetup.headerHtml, contains('Edited header'));
    expect(
      imported.document.pageSetup.headerHtml,
      isNot(contains('Original header')),
    );
  });

  test('a DOCX without Journal metadata requires copy conversion', () async {
    final word = await JournalExportFormat.word.render(
      '<p>Word text</p>',
      title: 'Word',
    );
    final imported = await JournalWordFile.decodeWithConversion(
      word,
      filenameTitle: 'Word',
    );
    expect(imported.converted, isTrue);
    expect(imported.document.html, contains('Word text'));
  });

  testWidgets('Word conversion explains the copy before opening', (
    tester,
  ) async {
    bool? accepted;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => accepted = await confirmJournalWordImport(
                context,
                'Wives.docx',
                compatibility: const JournalWordCompatibility([
                  'Tracked additions, deletions, or moves',
                ]),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('original DOCX will stay untouched'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Tracked additions, deletions, or moves'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(accepted, isFalse);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open copy'));
    await tester.pumpAndSettle();
    expect(accepted, isTrue);
  });

  testWidgets('incoming Word share uses the same conversion decision', (
    tester,
  ) async {
    final word = await JournalExportFormat.word.render(
      '<p>Shared text</p>',
      title: 'Shared',
    );
    ({JournalDocumentFile document, bool converted})? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await readIncomingJournalFile(
                context,
                {'title': 'Shared', 'extension': 'docx', 'bytes': word},
              ),
              child: const Text('Open share'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open share'));
    await tester.pumpAndSettle();
    expect(find.text('Open an editable Word copy?'), findsOneWidget);
    await tester.tap(find.text('Open copy'));
    await tester.pumpAndSettle();
    expect(result?.converted, isTrue);
    expect(result?.document.html, contains('Shared text'));
  });
}
