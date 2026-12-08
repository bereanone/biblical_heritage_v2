import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../journal/data/journal_export.dart';
import '../journal/data/journal_file_locations.dart';
import 'mobile_pdf_review.dart';
import 'pdf_journal_import.dart';
import 'pdf_reading_state.dart';
import 'pdf_source_document_store.dart';
import 'pdf_tag_send.dart';

const _channel = MethodChannel('studybible/pdf_review');

typedef RecentPdf = ({String path, String name, DateTime? lastUsed});
typedef PdfReviewResult = ({
  bool saved,
  String? quote,
  EditablePdfText? editableText,
});

Future<({EditablePdfText text, String path})> openPdfForJournal({
  File? file,
  RecentPdf? recent,
}) async {
  assert((file == null) != (recent == null));
  if (Platform.isMacOS) {
    final source = await _channel.invokeMapMethod<String, Object?>(
      'extractJournalText',
      {'path': ?file?.path, 'recentPath': ?recent?.path},
    );
    if (source case {'path': final String path, 'pages': final List pages}) {
      final text = await pdfLinesToJournal(
        Stream.fromIterable(pages.map(decodePdfImportPage)),
      );
      return (text: text, path: path);
    }
    throw const FormatException('Could not open this PDF.');
  }
  final localFile = file!;
  return (text: await readPdfFileForJournal(localFile), path: localFile.path);
}

Future<List<RecentPdf>> loadRecentPdfs() async {
  try {
    final files = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'recentFiles',
    );
    return [
      for (final file in files ?? const [])
        if (file case {'path': final String path, 'name': final String name})
          (
            path: path,
            name: name,
            lastUsed: switch (file['lastUsed']) {
              final int millis => DateTime.fromMillisecondsSinceEpoch(millis),
              _ => null,
            },
          ),
    ];
  } on MissingPluginException {
    return const [];
  }
}

Future<({File file, Directory directory})> _temporaryPdfPreview(
  Uint8List bytes,
) async {
  final directory = await Directory.systemTemp.createTemp(
    'journal-pdf-preview-',
  );
  final file = File('${directory.path}/preview.pdf');
  try {
    await file.writeAsBytes(bytes, flush: true);
    return (file: file, directory: directory);
  } catch (_) {
    await directory.delete(recursive: true);
    rethrow;
  }
}

Future<PdfReviewResult?> reviewPdf(
  BuildContext context, {
  required String title,
  Uint8List? bytes,
  File? file,
  RecentPdf? recent,
  bool allowInsert = false,
  bool rememberJournalLocation = false,
  String? editingDocumentId,
  bool documentReadPreview = false,
  String? sourceDocumentName,
  Future<bool> Function(BuildContext, PdfReadingState)? onEditDocument,
}) async {
  assert([bytes, file, recent].whereType<Object>().length == 1);
  if (Platform.isMacOS ||
      (bytes == null && (Platform.isIOS || Platform.isAndroid))) {
    File? source = file;
    String? lease;
    Directory? temporary;
    String resolvedTitle = title;
    if (Platform.isMacOS && bytes != null) {
      final preview = await _temporaryPdfPreview(bytes);
      temporary = preview.directory;
      source = preview.file;
    } else if (Platform.isMacOS) {
      final opened = await _channel.invokeMapMethod<String, Object?>(
        'openReader',
        {'path': ?file?.path, 'recentPath': ?recent?.path},
      );
      if (opened?['path'] case final String path) {
        source = File(path);
        lease = opened?['lease'] as String?;
        resolvedTitle = opened?['title'] as String? ?? title;
      } else {
        throw const FormatException('Could not open this PDF.');
      }
    }
    try {
      if (!context.mounted || source == null) return null;
      if (rememberJournalLocation && temporary == null) {
        try {
          await JournalFileLocations.rememberOpenedFile(source.path);
        } catch (_) {}
      }
      if (!context.mounted) return null;
      Future<bool> savePdfCopy([Uint8List? editedBytes]) async {
        final filename = journalExportName(title, fallback: 'PDF');
        final saved = await const MethodChannel('studybible/journal_files')
            .invokeMapMethod<String, Object?>('saveDocument', {
              'name': editedBytes != null
                  ? '$filename - edited.pdf'
                  : bytes == null
                  ? '$filename - copy.pdf'
                  : '$filename.pdf',
              'bytes': editedBytes ?? bytes ?? await source!.readAsBytes(),
              'directory': await JournalFileLocations.pickerDirectory(),
            });
        if (saved == null) return false;
        final original = saved['original'] ?? saved['pending'];
        if (original is Map && original['path'] is String) {
          if (editingDocumentId != null && editedBytes == null) {
            try {
              await PdfSourceDocumentStore.link(
                original['path'] as String,
                editingDocumentId,
              );
            } catch (_) {
              /* PDF saving succeeded. */
            }
          }
          try {
            await JournalFileLocations.rememberOpenedFile(
              original['path'] as String,
            );
          } catch (_) {
            /* Saving already succeeded. */
          }
        }
        return true;
      }

      final reader = MaterialPageRoute<MobilePdfReviewResult>(
        fullscreenDialog: true,
        builder: (_) => MobilePdfReview(
          file: source!,
          title: resolvedTitle,
          allowInsert: allowInsert,
          allowEdit: rememberJournalLocation && bytes == null,
          rememberReadingPosition: bytes == null || editingDocumentId != null,
          readingIdentity: editingDocumentId == null
              ? null
              : 'journal:$editingDocumentId',
          onEditDocument: onEditDocument,
          isExportPreview: bytes != null,
          isDocumentReadPreview: documentReadPreview,
          sourceDocumentName: sourceDocumentName,
          onSaveCopy: Platform.isMacOS ? () => savePdfCopy() : null,
          onSaveEditedCopy: Platform.isMacOS
              ? (bytes) => savePdfCopy(bytes)
              : null,
        ),
      );
      final result = await Navigator.of(
        context,
      ).push<MobilePdfReviewResult>(reader);
      return result == null
          ? null
          : (
              saved: result.saved,
              quote: result.quote,
              editableText: result.editableText,
            );
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete(recursive: true);
      }
      if (lease != null) {
        await _channel.invokeMethod<void>('closeReader', lease);
      }
    }
  }
  final dark = Theme.of(context).brightness == Brightness.dark;
  final directory = await JournalFileLocations.pickerDirectory();
  if (!context.mounted) return null;
  final filename = journalExportName(title, fallback: 'PDF');
  final result = await _channel.invokeMapMethod<String, Object?>('review', {
    'title': title,
    'dark': dark,
    'allowInsert': allowInsert,
    'fromJournal': rememberJournalLocation,
    'saveName': bytes == null ? '$filename - copy.pdf' : '$filename.pdf',
    'saveDirectory': directory,
    'bytes': ?bytes,
    'path': ?file?.path,
    'recentPath': ?recent?.path,
  });
  if (result == null) return null;
  if (rememberJournalLocation) await _rememberFile(result['filePath']);
  if (result['tagQuote'] case final String quote when context.mounted) {
    await sendPdfQuoteToTag(context, quote, title: title);
  }
  return (
    saved: result['saved'] == true,
    quote: result['quote'] as String?,
    editableText: null,
  );
}

/// Remembers the folder of a PDF the native reader opened or saved, for
/// the next time the Journal opens one.
Future<void> _rememberFile(Object? path) async {
  if (path is! String) return;
  try {
    await JournalFileLocations.rememberOpenedFile(path);
  } catch (_) {
    // A failed preference write should not discard a saved PDF or a quote.
  }
}
