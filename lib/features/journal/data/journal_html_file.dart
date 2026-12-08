import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as parser;

import 'journal_document_file.dart';
import 'journal_preserved_html.dart';

/// Retains standard HTML, including its styles, layout and embedded artwork.
/// The editor displays it in an offline, script-disabled document frame.
class JournalHtmlFile {
  static const maxBytes = 20 * 1024 * 1024;

  static JournalDocumentFile decode(
    Uint8List bytes, {
    required String filenameTitle,
  }) {
    if (bytes.length > maxBytes) {
      throw const FormatException('This HTML document is too large to open.');
    }
    final String source;
    try {
      source = utf8.decode(bytes).replaceFirst('\uFEFF', '');
    } on FormatException {
      throw const FormatException('Choose an HTML document saved as UTF-8.');
    }
    final retained = journalPreserveHtml(source);
    final document = parser.parse(retained);
    if (document.body!.text.trim().isEmpty &&
        document.querySelector('img') == null) {
      throw const FormatException('This HTML document has no content.');
    }
    if (utf8.encode(retained).length > JournalDocumentFile.maxBytes) {
      throw const FormatException(
        'This HTML document has too much content for one Journal document.',
      );
    }
    final title = document.querySelector('title')?.text.trim();
    return JournalDocumentFile(
      title: title == null || title.isEmpty ? filenameTitle : title,
      html: retained,
      links: const [],
      annotations: const [],
    );
  }
}
