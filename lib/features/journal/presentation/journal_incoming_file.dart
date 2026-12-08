import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/journal_document_file.dart';
import '../data/journal_html_file.dart';
import '../data/journal_word_file.dart';
import 'journal_word_import_dialog.dart';

Future<({JournalDocumentFile document, bool converted})?>
readIncomingJournalFile(BuildContext? context, Map event) async {
  final title = event['title'] as String;
  final bytes = event['bytes'] as Uint8List;
  if (event['extension'] == 'html' || event['extension'] == 'htm') {
    return (
      document: JournalHtmlFile.decode(bytes, filenameTitle: title),
      converted: false,
    );
  }
  final imported = await JournalWordFile.decodeWithConversion(
    bytes,
    filenameTitle: title,
  );
  if (!imported.converted) return imported;
  if (context == null ||
      !await confirmWordImportBytes(context, '$title.docx', bytes)) {
    return null;
  }
  return imported;
}
