import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_document_export.dart';
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_rtf_layout.dart';
import 'package:studybible2/features/journal/data/journal_rtf_reader.dart';
import 'package:studybible2/features/journal/data/journal_rtf_writer.dart';
import 'package:studybible2/features/journal/data/journal_text_file.dart';

const _page =
    '<html><head><title>T</title><style>p{color:red}</style></head><body>'
    '<h2>Timeline</h2>'
    '<p style="text-align:center"><strong>Bold</strong> <em>italic</em> '
    '<u>under</u> <s>gone</s> <span style="color:#336699;font-size:18pt">'
    'blue</span> <mark>marked</mark> {braces} \\slash “quotes” café</p>'
    '<ul><li><p>First</p></li><li><p>Second</p></li></ul>'
    '<ol><li><p>One</p></li></ol>'
    '<table><tr><td><p>left</p></td><td><p>right</p></td></tr>'
    '<tr><td><p>a</p></td><td><p>b</p></td></tr></table>'
    '<p><a href="https://example.com">link</a> after</p>'
    '</body></html>';

void main() {
  group('RTF', () {
    test('writes a file other apps can read', () {
      final rtf = journalRtf(_page);
      expect(rtf, startsWith(r'{\rtf1\ansi'));
      expect(rtf, endsWith('}'));
      expect(rtf, contains(r'\b'));
      expect(rtf, contains(r'\qc'));
      expect(rtf, contains(r'\{braces\}'));
      expect(rtf, contains(r'\\slash'));
      expect(rtf, contains(r'caf\u233?'));
      expect(rtf, contains(r'\red51\green102\blue153'));
      expect(rtf, contains(r'\fs36'));
      expect(rtf, contains(r'\trowd'));
      expect(rtf, contains('HYPERLINK "https://example.com"'));
      expect(rtf, isNot(contains('color:red')), reason: 'styles are skipped');
      expect(
        '{'.allMatches(rtf).length - r'\{'.allMatches(rtf).length,
        '}'.allMatches(rtf).length - r'\}'.allMatches(rtf).length,
        reason: 'groups are balanced',
      );
    });

    test('reads back what it writes', () {
      final html = journalRtfToHtml(journalRtf(_page));
      expect(html, contains('<h2>Timeline</h2>'));
      expect(html, contains('text-align:center'));
      expect(html, contains('<strong>Bold</strong>'));
      expect(html, contains('<em>italic</em>'));
      expect(html, contains('<u>under</u>'));
      expect(html, contains('<s>gone</s>'));
      expect(html, contains('color:#336699'));
      expect(html, contains('font-size:18.0pt'));
      expect(html, contains('{braces} \\slash “quotes” café'));
      expect(
        html,
        contains('<ul><li><p>First</p></li><li><p>Second</p></li></ul>'),
      );
      expect(html, contains('<ol><li><p>One</p></li></ol>'));
      expect(
        html,
        contains(
          '<table><tbody><tr><td><p>left</p></td><td><p>right</p></td></tr>'
          '<tr><td><p>a</p></td><td><p>b</p></td></tr></tbody></table>',
        ),
      );
      expect(html, contains('<a href="https://example.com">'));
      expect(html, contains('link'));
    });

    test('reads RTF saved by TextEdit', () {
      const textEdit = r'''{\rtf1\ansi\ansicpg1252\cocoartf2822
\cocoatextscaling0\cocoaplatform0{\fonttbl\f0\fswiss\fcharset0 Helvetica;\f1\fswiss\fcharset0 Helvetica-Bold;}
{\colortbl;\red255\green255\blue255;\red200\green0\blue0;}
{\*\expandedcolortbl;;\cssrgb\c80000\c0\c0;}
\margl1440\margr1440\vieww11520\viewh8400\viewkind0
\pard\tx720\tx1440\pardirnatural\qc\partightenfactor0

\f1\b\fs36 \cf0 Beloved\
\pard\tx720\pardirnatural\partightenfactor0
\f0\b0\fs24 \cf2 we are the sons of God \'96 1 John 3:2}''';
      final html = journalRtfToHtml(textEdit);
      expect(html, startsWith('<p style="text-align:center">'));
      expect(html, contains('<strong>Beloved</strong>'));
      expect(html, contains('font-size:18.0pt'));
      expect(html, contains('color:#c80000'));
      expect(html, contains('sons of God – 1 John 3:2'));
      expect(html, contains('font-family:Helvetica;'));
      expect(html, isNot(contains('Helvetica-Bold')));
    });

    test('reads RTF saved by Word, with Unicode, lists and pictures', () {
      final png = base64Encode(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
          '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      );
      final hex = base64Decode(
        png,
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final word =
          r'''{\rtf1\adeflang1025\ansi\ansicpg1252\uc1\deff0{\fonttbl{\f0 Times;}}{\*\generator Microsoft Word;}{\info{\author Someone}}{\stylesheet{\ql Normal;}}\pard\plain \ql\f0\fs24 Shalom \u1513\'3f\u1500\'3f\u1493\'3f\u1501\'3f\par {\listtext\pard\plain \f3 \u8226\'b7\tab}\pard\li720\fi-360 Grace\par {\pntext \'b7\tab}Peace\par ''' +
          '{\\*\\shppict{\\pict\\pngblip\\picwgoal300\\pichgoal300 $hex}}' +
          r'''{\nonshppict{\pict\wmetafile8 0102}}\par \pard After the list}''';
      final html = journalRtfToHtml(word);
      expect(html, contains('Shalom שלום'));
      expect(html, isNot(contains('Someone')));
      expect(html, isNot(contains('Normal')));
      expect(html, contains('<img src="data:image/png;base64,'));
      expect(html, contains('width="20" height="20"'));
      expect(html, contains('<p>After the list</p>'));
    });

    test('opens as a Journal document named after the file', () {
      final document = JournalRtfFile.decode(
        journalRtfBytes(_page),
        filenameTitle: 'Notes',
      );
      expect(document.title, 'Notes');
      expect(document.html, contains('Timeline'));
      expect(
        () => JournalRtfFile.decode(
          Uint8List.fromList(utf8.encode('not rtf')),
          filenameTitle: 'x',
        ),
        throwsFormatException,
      );
    });
  });

  group('Plain text', () {
    test('keeps words, paragraphs, list markers and table cells', () {
      expect(
        journalPlainTextFile(_page),
        'Timeline\n'
        'Bold italic under gone blue marked {braces} \\slash “quotes” café\n'
        '• First\n'
        '• Second\n'
        '1. One\n'
        'left\tright\n'
        'a\tb\n'
        'link after',
      );
    });

    test('each line opens as a paragraph, in any common encoding', () {
      expect(
        journalTextToHtml('One\r\n\r\nTwo <b>\n\n'),
        '<p>One</p><p></p><p>Two &lt;b&gt;</p>',
      );
      final utf16 = Uint8List.fromList([0xFF, 0xFE, 0x41, 0, 0xE9, 0]);
      expect(journalDecodeText(utf16), 'Aé');
      expect(
        journalDecodeText(Uint8List.fromList([0x63, 0x61, 0x66, 0xE9])),
        'café',
      );
      expect(
        () => JournalTextFile.decode(
          Uint8List.fromList(utf8.encode('  \n')),
          filenameTitle: 'x',
        ),
        throwsFormatException,
      );
    });
  });

  test('Save As and Export offer RTF and plain text', () async {
    expect(
      JournalExportFormat.values.map((format) => format.extension),
      containsAll(['rtf', 'txt']),
    );
    expect(JournalExportFormat.fromName('Notes.RTF'), JournalExportFormat.rtf);
    expect(JournalExportFormat.fromName('Notes.txt'), JournalExportFormat.text);
    expect(JournalExportFormat.fromName('Notes.htm'), JournalExportFormat.html);
    expect(
      JournalExportFormat.fromName('Notes.docx'),
      JournalExportFormat.word,
    );
    expect(journalExportFileName('Notes.rtf', extension: 'txt'), 'Notes.txt');
    final text = await JournalExportFormat.text.render(_page, title: 'T');
    expect(utf8.decode(text), startsWith('Timeline\n'));
    final rtf = await JournalExportFormat.rtf.render(_page, title: 'T');
    expect(ascii.decode(rtf), startsWith(r'{\rtf1'));
  });

  group('RTF layout', () {
    const page =
        '<h1>Title</h1>'
        '<h3 style="text-align:center">Sub</h3>'
        '<p style="margin-left:48px;text-indent:-24px;margin-top:12pt;'
        'margin-bottom:3pt;line-height:1.5">'
        '<span style="font-family: &quot;Times New Roman&quot;, serif">Times</span> '
        '<span style="font-family:Arial">Arial</span> plain</p>';

    test('writes fonts, headings, spacing and indents', () {
      final rtf = journalRtf(page);
      expect(rtf, contains('{FfTWOFfnilFfcharset0 Times New Roman;}'.rtf));
      expect(rtf, contains('{FfTHREEFfnilFfcharset0 Arial;}'.rtf));
      expect(
        rtf,
        contains('{Fs1Foutlinelevel0Fsbasedon0Fsnext0 heading 1;}'.rtf),
      );
      expect(rtf, contains('FqcFs3Foutlinelevel2'.rtf));
      expect(rtf, contains('Fli720Ffi-360Fsb240Fsa60Fsl360Fslmult1'.rtf));
      expect(rtf, contains('{FfTWO Times}'.rtf));
    });

    test('reads them back the way they were', () {
      final html = journalRtfToHtml(journalRtf(page));
      expect(html, contains('<h1>Title</h1>'));
      expect(html, contains('<h3 style="text-align:center">Sub</h3>'));
      expect(
        html,
        contains(
          '<p style="margin-left:48px;text-indent:-24px;margin-top:12pt;'
          'margin-bottom:3pt;line-height:1.5">',
        ),
      );
      expect(html, contains("font-family:'Times New Roman'"));
      expect(html, contains('font-family:Arial'));
      expect(html, isNot(contains('Georgia')));
    });

    test('reads Word headings by style name or outline level', () {
      final html = journalRtfToHtml(
        File(
          'test/features/journal/fixtures/word_headings.rtf',
        ).readAsStringSync(),
      );
      expect(html, contains('<h1>Chapter One</h1>'));
      expect(html, contains('<h2>Part A</h2>'));
      expect(
        html,
        contains(
          '<p style="margin-left:48px;text-indent:-24px;margin-top:6pt;'
          'margin-bottom:12pt;line-height:1.5">'
          '<span style="font-family:Arial">Arial words</span> and Times</p>',
        ),
      );
      expect(html, isNot(contains('Default Paragraph Font')));
      expect(html, isNot(contains('panose')));
    });

    test('font names TextEdit writes become family names', () {
      expect(journalRtfCssFont('TimesNewRomanPSMT'), "'Times New Roman'");
      expect(journalRtfCssFont('ArialMT'), 'Arial');
      expect(journalRtfCssFont('Helvetica-Bold'), 'Helvetica');
      expect(journalRtfCssFont('Georgia'), 'Georgia');
    });
  });
}

/// Test text written with F for a backslash, so it survives copying.
extension on String {
  String get rtf => replaceAll(
    'F',
    String.fromCharCode(92),
  ).replaceAll('TWO', '2').replaceAll('THREE', '3');
}
