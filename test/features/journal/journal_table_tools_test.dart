import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/data/journal_table_layout.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';

const merged =
    '<table><tbody><tr>'
    '<td colspan="2" rowspan="2" colwidth="120,180" data-journal-borders="right bottom"><p>A</p><p><strong>B</strong></p></td>'
    '<td colwidth="100"><p>C</p></td></tr><tr><td colwidth="100"><p>F</p></td></tr>'
    '</tbody></table>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'merged structure, borders and resized widths survive editable Word export',
    () async {
      final note = JournalDocumentFile(
        title: 'Merged table',
        html: merged,
        links: [],
        annotations: [],
      );
      final normalized = JournalDocumentFile.decode(note.encode());
      final cell = html.parseFragment(normalized.html).querySelector('td')!;
      expect(cell.attributes['colspan'], '2');
      expect(cell.attributes['rowspan'], '2');
      expect(cell.attributes['colwidth'], '120,180');
      expect(cell.attributes['data-journal-borders'], 'right bottom');
      final bytes = await JournalWordFile.encode(note);
      final archive = ZipDecoder().decodeBytes(bytes);
      final xml = XmlDocument.parse(
        utf8.decode(archive.findFile('word/document.xml')!.content),
      );
      expect(
        xml
            .findAllElements('w:gridCol')
            .map((e) => e.getAttribute('w:w'))
            .toList(),
        ['1800', '2700', '1500'],
      );
      expect(
        xml
            .findAllElements('w:gridSpan')
            .any((e) => e.getAttribute('w:val') == '2'),
        isTrue,
      );
      expect(
        xml
            .findAllElements('w:vMerge')
            .any((e) => e.getAttribute('w:val') == 'restart'),
        isTrue,
      );
      expect(xml.findAllElements('w:vMerge').length, greaterThanOrEqualTo(2));
      expect(
        (await JournalWordFile.decode(bytes, filenameTitle: 'Merged')).html,
        normalized.html,
      );
    },
  );

  test('portable HTML and native PDF keep saved column proportions', () async {
    final exported = journalDocumentHtml(
      const JournalDocument(
        id: 'table-export',
        title: 'Merged table',
        html: merged,
        revision: 1,
        updated: 0,
      ),
      [],
    );
    expect(journalNeedsWebLayout(exported), isTrue);
    final table = html.parse(exported).querySelector('table')!;
    expect(journalTableColumnWidths(table), [120, 180, 100]);
    expect(
      table.querySelectorAll('col').map((e) => e.attributes['style']).toList(),
      ['width: 30.0000%', 'width: 45.0000%', 'width: 25.0000%'],
    );
    expect(table.querySelector('td')!.attributes['rowspan'], '2');
    const output = String.fromEnvironment('TABLE_REVIEW');
    if (output.isNotEmpty) {
      await File('$output/merged-table.html').writeAsString(exported);
    }
  });
}
