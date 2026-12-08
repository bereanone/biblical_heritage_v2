import 'dart:convert';
import 'dart:io';

import 'package:pdfrx/pdfrx.dart';

import '../dictionary/data/webster_dictionary.dart';
import '../journal/data/journal_document_file.dart';

typedef EditablePdfText = ({String html, int pagesWithoutText});
typedef PdfImportLine = ({String text, PdfRect? bounds});

final _lineBreak = RegExp(r'\r\n|\r|\n');
final _wordBeforeHyphen = RegExp(r'([A-Za-z]+)-$');
final _wordAfterHyphen = RegExp(r'^[A-Za-z]+');
final _uppercase = RegExp(r'[A-Z]{2}');
final _pageNumber = RegExp(r'^\d{1,5}$');
final _sentenceEnd = RegExp(r'''[.!?][”’"')]*$''');

Future<EditablePdfText> readPdfFileForJournal(File file) async {
  await pdfrxFlutterInitialize();
  final PdfDocument document;
  try {
    document = await PdfDocument.openFile(file.path);
  } on PdfPasswordException {
    throw const FormatException(
      'Unlock this PDF before opening it in Journal.',
    );
  } on PdfException {
    throw const FormatException('Could not open this PDF.');
  }
  try {
    return await extractPdfForJournal(document);
  } finally {
    await document.dispose();
  }
}

Future<EditablePdfText> extractPdfForJournal(PdfDocument document) async {
  if (document.permissions?.allowsCopying == false) {
    throw const FormatException('This PDF restricts copying text.');
  }
  return pdfLinesToJournal(
    Stream.fromIterable(document.pages).asyncMap(
      (page) async => _linesFromPageText(await page.loadStructuredText()),
    ),
  );
}

List<PdfImportLine> _linesFromPageText(PdfPageText page) {
  var offset = 0;
  return page.fullText.split('\n').map((text) {
    PdfRect? bounds;
    final end = offset + text.length;
    if (end <= page.charRects.length) {
      for (var index = offset; index < end; index++) {
        final rect = page.charRects[index];
        if (rect.isNotEmpty) bounds = bounds?.merge(rect) ?? rect;
      }
    }
    offset = end + 1;
    return (text: text, bounds: bounds);
  }).toList();
}

List<PdfImportLine> decodePdfImportPage(Object? page) {
  if (page is String) return _plainLines(page);
  return [
    for (final line in (page as List).cast<Map>())
      (
        text: line['text'] as String,
        bounds: switch (line['bounds']) {
          [final num left, final num top, final num right, final num bottom] =>
            PdfRect(
              left.toDouble(),
              top.toDouble(),
              right.toDouble(),
              bottom.toDouble(),
            ),
          _ => null,
        },
      ),
  ];
}

List<PdfImportLine> _plainLines(String page) => [
  for (final text in page.split(_lineBreak)) (text: text, bounds: null),
];

Future<EditablePdfText> pdfTextToJournal(Stream<String> pages) =>
    pdfLinesToJournal(pages.map(_plainLines));

Future<EditablePdfText> pdfLinesToJournal(
  Stream<List<PdfImportLine>> pages,
) async {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  final splits = <String, bool>{};
  final html = StringBuffer();
  var bytes = 0;
  var pagesWithoutText = 0;
  await for (final page in pages) {
    final blocks = _pageBlocks(page);
    if (blocks.isEmpty) {
      pagesWithoutText++;
      continue;
    }
    for (final block in blocks) {
      final tag = block.heading == 0 ? 'p' : 'h${block.heading}';
      final text = await _reflow(block.lines, splits);
      final alignment = block.centered ? ' style="text-align: center"' : '';
      final escaped = '<$tag$alignment>${escape.convert(text)}</$tag>';
      bytes += utf8.encode(escaped).length;
      if (bytes > JournalDocumentFile.maxBytes) {
        throw const FormatException(
          'This PDF has too much text for one Journal note.',
        );
      }
      html.write(escaped);
    }
  }
  if (html.isEmpty) {
    throw const FormatException(
      'This PDF has no selectable text. Scanned pages need OCR.',
    );
  }
  return (html: html.toString(), pagesWithoutText: pagesWithoutText);
}

typedef _Block = ({int heading, bool centered, List<String> lines});

List<_Block> _pageBlocks(List<PdfImportLine> page) {
  final measures = page.map((line) => line.bounds).nonNulls.toList();
  final heights = measures.map((bounds) => bounds.height).toList()..sort();
  final typicalHeight = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
  final widest = measures.fold(
    PdfRect.empty,
    (largest, rect) => rect.width > largest.width ? rect : largest,
  );
  final width = widest.width;
  final center = widest.center.x;
  final blocks = <_Block>[];
  PdfImportLine? previous;
  for (final line in page) {
    final text = line.text.trim();
    if (text.isEmpty) {
      previous = null;
      continue;
    }
    final bounds = line.bounds;
    final centered =
        bounds != null &&
        bounds.width < width * 0.98 &&
        (bounds.center.x - center).abs() < typicalHeight * 0.9;
    final heading = bounds == null || heights.length < 3 || text.length > 90
        ? 0
        : bounds.height >= typicalHeight * 1.55
        ? 1
        : centered &&
              (bounds.height >= typicalHeight * 1.28 ||
                  (_uppercase.hasMatch(text) && text.toUpperCase() == text))
        ? 2
        : 0;
    final number = centered && _pageNumber.hasMatch(text);
    final preceding = previous?.bounds;
    final gap = bounds == null || preceding == null
        ? 0.0
        : preceding.bottom - bounds.top;
    final paragraphBreak =
        bounds != null &&
        preceding != null &&
        (gap > typicalHeight * 0.30 ||
            (preceding.width < width * 0.88 &&
                (bounds.left - preceding.left > typicalHeight * 0.16 ||
                    _sentenceEnd.hasMatch(previous!.text.trimRight()))));
    if (previous == null ||
        number ||
        blocks.last.heading != heading ||
        (paragraphBreak && heading == 0) ||
        (heading > 0 &&
            (blocks.last.centered != centered || gap > typicalHeight * 0.6))) {
      blocks.add((
        heading: heading,
        centered: centered && (heading > 0 || number),
        lines: [text],
      ));
    } else {
      blocks.last.lines.add(text);
    }
    previous = number ? null : line;
  }
  return blocks;
}

Future<String> _reflow(List<String> lines, Map<String, bool> splits) async {
  final text = StringBuffer();
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    if (index + 1 == lines.length) {
      text.write(line);
      break;
    }
    final next = lines[index + 1];
    if (line.endsWith('\u00ad')) {
      text.write(line.substring(0, line.length - 1));
      continue;
    }
    final left = _wordBeforeHyphen.firstMatch(line)?.group(1);
    final right = _wordAfterHyphen.stringMatch(next);
    if (left != null && right != null) {
      final key = '$left-$right'.toLowerCase();
      final join = splits[key] ??= await _knownSplitWord(left, right);
      text.write(join ? line.substring(0, line.length - 1) : line);
    } else {
      text.write('$line ');
    }
  }
  return text.toString();
}

Future<bool> _knownSplitWord(String left, String right) async {
  try {
    final dictionary = WebsterDictionary.instance;
    return await dictionary.lookup('$left$right') != null &&
        (await dictionary.lookup(left) == null ||
            await dictionary.lookup(right) == null);
  } catch (_) {
    // Without the optional dictionary asset, retain the source hyphen.
    return false;
  }
}
