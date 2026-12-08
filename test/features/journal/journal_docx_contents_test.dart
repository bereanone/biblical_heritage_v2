import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:docx_creator/docx_creator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('semantic HTML exports real headings and populated standard Word TOC', () async {
    const source = '<!doctype html><html><head><style>h2{color:navy}</style></head>'
        '<body><header><h1>Cover title</h1></header><nav><h2>Contents</h2>'
        '<a href="#chapter">The Storm Clouds Gather</a></nav><main>'
        '<section id="chapter"><h2>The Storm Clouds Gather</h2><p>First paragraph.</p>'
        '<h3>The Seven Thunders</h3><p>Last paragraph.</p></section></main></body></html>';
    final bytes = await JournalWordFile.encode(const JournalDocumentFile(
      title: 'Book', html: source, links: [], annotations: [],
    ));
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = XmlDocument.parse(utf8.decode(archive.findFile('word/document.xml')!.content));
    final toc = xml.findAllElements('w:sdtContent').single;
    expect(toc.findAllElements('w:instrText').single.innerText, contains('TOC'));
    expect(toc.findAllElements('w:t').map((node) => node.innerText), [
      'The Storm Clouds Gather', 'The Seven Thunders',
    ]);
    final styles = xml.findAllElements('w:pStyle').map((node) => node.getAttribute('w:val'));
    expect(styles, containsAll(['Heading2', 'Heading3']));
    expect(styles, isNot(contains('Heading1')), reason: 'Cover title must not enter the TOC.');
    // Other processors receive real Word paragraphs, not one flattened block.
    expect(xml.findAllElements('w:p').length, greaterThan(5));
    expect(xml.findAllElements('w:t').map((node) => node.innerText), containsAll(['First paragraph.', 'Last paragraph.']));
    archive.removeFile(archive.findFile('customXml/biblicalHeritageJournal.xml')!);
    final reopened = await JournalWordFile.decode(ZipEncoder().encodeBytes(archive), filenameTitle: 'Book');
    expect(reopened.html, contains('data-journal-toc="true"'));
    expect(html.parseFragment(reopened.html).querySelectorAll('h2').map((node) => node.text), contains('The Storm Clouds Gather'));
  });

  test('text sharing a Word run with tabs or breaks is retained on import', () async {
    final document = DocxDocumentBuilder()..add(DocxParagraph(children: [
      DocxText('1.'), DocxText('The Storm Clouds Gather'),
    ]));
    final bytes = await DocxExporter().exportToBytes(document.build());
    final archive = ZipDecoder().decodeBytes(bytes);
    final part = archive.findFile('word/document.xml')!;
    final xml = XmlDocument.parse(utf8.decode(part.content));
    final run = xml.findAllElements('w:r').last;
    run.children.insert(0, XmlElement(XmlName('w:tab')));
    run.children.addAll([
      XmlElement(XmlName('w:br')),
      XmlElement(XmlName('w:t'), [], [XmlText('More light')]),
    ]);
    archive.removeFile(part);
    archive.addFile(ArchiveFile.string('word/document.xml', xml.toXmlString()));
    final reopened = await JournalWordFile.decode(ZipEncoder().encodeBytes(archive), filenameTitle: 'Book');
    final text = html.parseFragment(reopened.html).text!;
    expect(text, contains('The Storm Clouds Gather'));
    expect(text, contains('More light'));
  });
}
