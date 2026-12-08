import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:studybible2/features/journal/data/journal_pdf_html.dart';
import 'package:studybible2/features/journal/data/journal_document_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('PDF shading retains the cover gradient alpha and is idempotent', () {
    const html =
        '<style>.cover:after{background:linear-gradient(rgba(8,9,12,.18) 0%,rgba(8,9,12,.02) 38%,rgba(8,9,12,.58) 66%,rgba(8,9,12,.94) 100%)}</style><p>Title</p>';
    final prepared = journalPdfHtml(html);
    final data = RegExp(
      r'data:image/png;base64,([A-Za-z0-9+/=]+)',
    ).firstMatch(prepared)![1]!;
    final bitmap = image.decodePng(base64Decode(data))!;
    expect(bitmap.width, 1);
    expect(bitmap.height, 2048);
    expect(bitmap.getPixel(0, 0).a, closeTo(46, 1));
    expect(bitmap.getPixel(0, (2047 * .38).round()).a, closeTo(5, 1));
    expect(bitmap.getPixel(0, 2047).a, closeTo(240, 1));
    expect(bitmap.getPixel(0, 2047).r, 8);
    expect(prepared, contains('100% 100% no-repeat'));
    expect(journalPdfHtml(prepared), prepared);
    expect(prepared, endsWith('<p>Title</p>'));
  });
  test('unsupported and opaque gradients remain untouched', () {
    for (final css in [
      'linear-gradient(45deg,rgba(0,0,0,.3),transparent)',
      'linear-gradient(#fff,#000)',
      'linear-gradient(rgba(0,0,0,.3) 150%,transparent)',
    ]) {
      final html = '<style>.box{background:$css}</style>';
      expect(journalPdfHtml(html), html);
    }
  });
  test(
    'HTML export retains editable CSS and artwork rather than the PDF copy',
    () async {
      const html =
          '<style>.box{background:linear-gradient(#0008,transparent)}</style>';
      final bytes = await JournalExportFormat.html.render(html, title: 'Book');
      expect(utf8.decode(bytes), html);
    },
  );

  for (final direction in [
    '',
    'to bottom',
    '180deg',
    'to top',
    '0deg',
    '360deg',
    'to right',
    '90deg',
    'to left',
    '270deg',
  ]) {
    test('PDF gradient preserves orientation: $direction', () {
      final prefix = direction.isEmpty ? '' : '$direction,';
      final bitmap = _bitmap(
        journalPdfHtml(
          '<style>.box{background:linear-gradient('
          '${prefix}rgba(255,0,0,.5),#00f)}</style>',
        ),
      );
      final horizontal = [
        'to right',
        '90deg',
        'to left',
        '270deg',
      ].contains(direction);
      final reverse = [
        'to top',
        '0deg',
        '360deg',
        'to left',
        '270deg',
      ].contains(direction);
      expect(bitmap.width, horizontal ? 2048 : 1);
      expect(bitmap.height, horizontal ? 1 : 2048);
      final redOffset = reverse ? 2047 : 0;
      final blueOffset = reverse ? 0 : 2047;
      final red = bitmap.getPixel(
        horizontal ? redOffset : 0,
        horizontal ? 0 : redOffset,
      );
      final blue = bitmap.getPixel(
        horizontal ? blueOffset : 0,
        horizontal ? 0 : blueOffset,
      );
      expect([red.r, red.g, red.b, red.a], [255, 0, 0, 128]);
      expect([blue.r, blue.g, blue.b, blue.a], [0, 0, 255, 255]);
    });
  }

  test(
    'PDF gradient fills unspecified stops and accepts percentage colors',
    () {
      final bitmap = _bitmap(
        journalPdfHtml(
          '<style>.box{background:linear-gradient('
          '#f008,rgb(0% 100% 0% / 50%),#00f8)}</style>',
        ),
      );
      final middle = bitmap.getPixel(0, 1024);
      expect(middle.r, closeTo(0, 1));
      expect(middle.g, closeTo(255, 1));
      expect(middle.b, closeTo(0, 1));
      expect(middle.a, closeTo(128, 1));
    },
  );

  test('PDF background-image retains important and surrounding declarations', () {
    const html =
        '<p style="color:red;background-image:linear-gradient('
        '#0008,transparent) !important;opacity:.9">Text</p>';
    final prepared = journalPdfHtml(html);
    expect(
      prepared,
      startsWith(
        '<p style="color:red;background-image:url(data:image/png;base64,',
      ),
    );
    expect(
      prepared,
      contains(' !important;background-size:100% 100% !important;'),
    );
    expect(
      prepared,
      endsWith('background-repeat:no-repeat !important;opacity:.9">Text</p>'),
    );
    expect(journalPdfHtml(prepared), prepared);
    const layers =
        '<p style="background:linear-gradient(#0008,transparent),url(cover.png)">Text</p>';
    expect(journalPdfHtml(layers), layers);
  });

  test('PDF cover fitting works with and without a head and is idempotent', () {
    for (final html in [
      '<html><head></head><body class="original-cover">Title</body></html>',
      '<div class="original-cover">Title</div>',
    ]) {
      final prepared = journalPdfHtml(html);
      expect(prepared, contains('aspect-ratio:8.5/11!important'));
      expect('journal-pdf-cover-fit'.allMatches(prepared), hasLength(1));
      expect(journalPdfHtml(prepared), prepared);
    }
  });
}

image.Image _bitmap(String html) {
  final data = RegExp(
    r'data:image/png;base64,([A-Za-z0-9+/=]+)',
  ).firstMatch(html)![1]!;
  return image.decodePng(base64Decode(data))!;
}
