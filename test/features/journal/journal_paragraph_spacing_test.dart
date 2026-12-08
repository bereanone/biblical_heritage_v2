import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:docx_creator/docx_creator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_word_document.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';
import 'package:studybible2/features/journal/data/journal_word_spacing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CSS paragraph spacing units convert once to Word twips', () {
    for (final entry in {
      '16px': 240,
      '12pt': 240,
      '.5in': 720,
      '2.54cm': 1440,
      '25.4mm': 1440,
      '3pc': 720,
    }.entries) {
      expect(journalCssTwips(entry.key), entry.value, reason: entry.key);
    }
    for (final invalid in ['2em', '25%', 'NaNpt', '2garbage', '1..2pt']) {
      expect(journalCssTwips(invalid), isNull, reason: invalid);
    }
    expect(
      const JournalWordSpacing().forProperties({'margin-top': '96pt'}).before,
      1920,
    );
    expect(
      const JournalWordSpacing().forProperties({'margin-top': '0'}).before,
      0,
    );
    expect(
      const JournalWordSpacing().forProperties({'margin-top': '-12pt'}).before,
      isNull,
    );
  });

  test(
    'rich HTML before/after spacing survives journal save and Word reopening',
    () async {
      final source = JournalDocumentFile.cleanHtml(
        '<h2 style="margin-top:16px;margin-bottom:6pt">Study title</h2>'
        '<p style="margin-top:9pt;margin-bottom:8px">Faith '
        '<a href="studybible://promise/12">promise</a></p>',
      );
      expect(source, contains('margin-top: 16px'));
      final note = JournalDocumentFile(
        title: 'Study',
        html: source,
        links: [],
        annotations: [],
      );
      final bytes = await JournalWordFile.encode(note);
      final archive = ZipDecoder().decodeBytes(bytes);
      final xml = utf8.decode(archive.findFile('word/document.xml')!.content);
      expect(xml, contains('w:before="240"'));
      expect(xml, contains('w:before="180"'));
      expect(xml, contains('w:after="120"'));
      final reopened = await JournalWordFile.decode(
        bytes,
        filenameTitle: 'Study',
      );
      expect(reopened.html, source);
      expect(reopened.html, contains('studybible://promise/12'));
    },
  );

  test(
    'ordinary Word import restores paragraph spacing without a Journal snapshot',
    () async {
      const source =
          '<p style="margin-top:16px;margin-bottom:7.25pt">Ordinary Word paragraph.</p>';
      final bytes = await DocxExporter().exportToBytes(
        journalWordDocument(source),
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(archive.findFile('customXml/biblicalHeritageJournal.xml'), isNull);
      final reopened = await JournalWordFile.decode(
        bytes,
        filenameTitle: 'Imported',
      );
      expect(reopened.html, contains('margin-top: 12.0pt'));
      expect(reopened.html, contains('margin-bottom: 7.25pt'));
      expect(reopened.html, contains('Ordinary Word paragraph.'));
    },
  );

  test('Word and PDF builders share the same paragraph spacing', () {
    const source =
        '<p style="margin-top:16px;margin-bottom:7.25pt;line-height:1.5">Reading</p>';
    for (final forPdf in [false, true]) {
      final document = journalWordDocument(source, forPdf: forPdf);
      final paragraph = document.elements.whereType<DocxParagraph>().single;
      expect(paragraph.spacingBefore, 240);
      expect(paragraph.spacingAfter, 145);
      expect(paragraph.lineSpacing, 360);
    }
  });
}
