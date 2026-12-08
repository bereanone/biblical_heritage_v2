import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_word_file.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'resized transparent shape stays a standard PNG in Word and reopens',
    () async {
      final bitmap = image.Image(width: 160, height: 80, numChannels: 4);
      image.fill(bitmap, color: image.ColorRgba8(50, 79, 110, 128));
      final png = image.encodePng(bitmap);
      final source =
          '<p><img width="160" src="data:image/png;base64,${base64Encode(png)}" '
          'data-journal-shape="rectangle #324f6e #943d40 8 0 50 75"></p>';
      final clean = JournalDocumentFile.cleanHtml(source);
      expect(clean, contains('rectangle #324f6e #943d40 8 0 50 75'));
      final note = JournalDocumentFile(
        title: 'Shape',
        html: clean,
        links: const [],
        annotations: const [],
      );
      final bytes = await JournalWordFile.encode(note);
      final archive = ZipDecoder().decodeBytes(bytes);
      final media = archive.files.where(
        (part) =>
            part.name.startsWith('word/media/') && part.name.endsWith('.png'),
      );
      expect(media, isNotEmpty);
      final embedded = image.decodePng(media.first.content)!;
      expect(embedded.width, 160);
      expect(embedded.height, 80);
      expect(embedded.getPixel(80, 40).a, 128);
      final reopened = await JournalWordFile.decode(
        bytes,
        filenameTitle: 'Shape',
      );
      expect(reopened.html, clean);
    },
  );
}
