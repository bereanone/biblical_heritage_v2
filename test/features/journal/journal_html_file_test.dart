import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_document_export.dart';
import 'package:studybible2/features/journal/data/journal_html_file.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('keeps ordinary semantic content and removes executable HTML', () {
    final result = JournalHtmlFile.decode(
      Uint8List.fromList(
        utf8.encode(
          '<title>Test</title><main><article><h1>Heading</h1><section><p>Keep <em>these words</em>.</p></section></article></main><script>bad()</script><iframe src="https://example.com"></iframe>',
        ),
      ),
      filenameTitle: 'Fallback',
    );
    expect(result.html, contains('<em>these words</em>'));
    expect(result.html, isNot(contains('bad()')));
    expect(result.html, isNot(contains('iframe')));
  });
  test('exports standard UTF-8 HTML, not a private document wrapper', () async {
    const source =
        '<!doctype html><html><head><title>Book</title></head><body><h1>Chapter</h1><p>Text</p></body></html>';
    final bytes = await JournalExportFormat.html.render(source, title: 'Book');
    expect(utf8.decode(bytes), source);
    expect(
      JournalHtmlFile.decode(bytes, filenameTitle: 'Fallback').html,
      contains('Text'),
    );
  });
  test(
    'keeps the complete HTML and styles unchanged through save and reopen',
    () {
      const source =
          '<!doctype html>\n<html lang="en"><head><style>'
          '.cover{position:relative;background:linear-gradient(#123,#456)}'
          '.title span{font-style:italic;color:#d9cdb8}'
          '</style></head><body><header class="cover"><h1 class="title">'
          'Title<span>Subtitle</span></h1><div style="height:1px;background:#c9a769"></div>'
          '</header><main><h2 id="chapter">Chapter</h2><p>Original text.</p>'
          '</main><nav><a href="#chapter">Chapter</a></nav></body></html>';
      final file = JournalHtmlFile.decode(
        Uint8List.fromList(utf8.encode(source)),
        filenameTitle: 'Book',
      );
      expect(file.html, source);
      expect(JournalDocumentFile.decode(file.encode()).html, source);
      final note = JournalDocument(
        id: 'id',
        title: 'Book',
        html: file.html,
        revision: 1,
        updated: 0,
      );
      expect(journalDocumentHtml(note, const []), source);
      expect(JournalDocument.legacyHeading('Book', source), isEmpty);
    },
  );
  test(
    'strips executable attributes while retaining CSS and semantic structure',
    () {
      const source =
          '<!doctype html><html><head><style>.cover{color:gold}</style>'
          '<meta http-equiv="refresh" content="0;url=https://example.com">'
          '</head><body onload="bad()"><header class="cover"><h1>Title</h1></header>'
          '<p><a href="java&#10;script:bad()">Words</a></p><script>bad()</script></body></html>';
      final file = JournalHtmlFile.decode(
        Uint8List.fromList(utf8.encode(source)),
        filenameTitle: 'Book',
      );
      expect(file.html, contains('.cover{color:gold}'));
      expect(file.html, contains('<header class="cover">'));
      expect(file.html, isNot(contains('bad()')));
      expect(file.html, isNot(contains('http-equiv="refresh"')));
    },
  );
}
