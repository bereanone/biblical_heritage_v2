import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/pdf_journal_import.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reflows wrapped text and keeps paragraph boundaries in page order',
    () async {
      final result = await pdfTextToJournal(
        Stream.fromIterable([
          'First line\r\n  continued.\r\n\r\nSecond & <third>.',
          'Later page.',
        ]),
      );

      expect(
        result.html,
        '<p>First line continued.</p><p>Second &amp; &lt;third&gt;.</p>'
        '<p>Later page.</p>',
      );
      expect(result.pagesWithoutText, 0);
    },
  );

  test('counts pages without selectable text in a mixed PDF', () async {
    final result = await pdfTextToJournal(
      Stream.fromIterable(['   ', 'Text after a scan.', '']),
    );

    expect(result.html, '<p>Text after a scan.</p>');
    expect(result.pagesWithoutText, 2);
  });

  test('rejects an image-only PDF instead of creating an empty note', () {
    expect(
      pdfTextToJournal(Stream.value('  ')),
      throwsA(isA<FormatException>()),
    );
  });

  test('uses line positions for headings and paragraph breaks', () async {
    final result = await pdfLinesToJournal(
      Stream.value([
        (text: 'Book Title', bounds: const PdfRect(35, 130, 165, 108)),
        (
          text: 'A first line of a paragraph',
          bounds: const PdfRect(10, 100, 190, 90),
        ),
        (
          text: 'continues and ends here.',
          bounds: const PdfRect(10, 89, 145, 79),
        ),
        (text: 'A SECTION TITLE', bounds: const PdfRect(50, 70, 150, 60)),
        (
          text: 'The next paragraph starts.',
          bounds: const PdfRect(10, 59, 190, 49),
        ),
        (
          text: 'Another paragraph follows.',
          bounds: const PdfRect(10, 39, 190, 29),
        ),
      ]),
    );

    expect(
      result.html,
      '<h1 style="text-align: center">Book Title</h1>'
      '<p>A first line of a paragraph continues and ends here.</p>'
      '<h2 style="text-align: center">A SECTION TITLE</h2>'
      '<p>The next paragraph starts.</p><p>Another paragraph follows.</p>',
    );
  });

  test('joins discretionary hyphens without dictionary data', () async {
    final result = await pdfTextToJournal(Stream.value('An exam\u00ad\nple.'));
    expect(result.html, '<p>An example.</p>');
  });

  test('rejoins dictionary words and preserves compound hyphens', () async {
    final result = await pdfTextToJournal(
      Stream.value('The sec-\nond chapter is well-\nknown.'),
    );
    expect(result.html, '<p>The second chapter is well-known.</p>');
  });
}
