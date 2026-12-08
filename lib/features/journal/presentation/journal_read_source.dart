import 'dart:convert';
import 'dart:typed_data';

import 'journal_webview.dart';

import '../data/journal_document_export.dart';
import '../data/journal_document_file.dart';
import '../data/journal_export.dart';
import '../data/journal_repository.dart';
import 'journal_editor.dart';

/// Returns the user's linked file name without making Read depend on that
/// optional reference being valid or still reachable.
String? journalReadSourceName(String? original) {
  if (original == null) return null;
  try {
    final decoded = jsonDecode(original);
    final name = decoded is Map ? decoded['name'] : null;
    return name is String && name.trim().isNotEmpty ? name : null;
  } catch (_) {
    return null;
  }
}

/// Creates the disposable reading copy from the current editable document.
/// The linked DOCX and its Journal content are never converted or replaced.
Future<Uint8List> renderJournalReadPreview(
  JournalDocument note,
  JournalDocumentFile snapshot,
  WebViewController? editor,
) async {
  final html = await layoutJournalPictures(
    editor,
    journalDocumentHtml(
      note,
      snapshot.links,
      annotations: snapshot.annotations,
    ),
  );
  return JournalExportFormat.pdf.render(
    html,
    title: note.title,
    pageSetup: note.pageSetup,
  );
}
