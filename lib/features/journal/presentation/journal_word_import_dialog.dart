import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/journal_word_compatibility.dart';

Future<bool> confirmWordImportFile(
  BuildContext context,
  String filename,
  File file, {
  Uint8List? bytes,
}) async => confirmWordImportBytes(
  context,
  filename,
  bytes ?? await file.readAsBytes(),
);

Future<bool> confirmWordImportBytes(
  BuildContext context,
  String filename,
  Uint8List bytes,
) async {
  JournalWordCompatibility? compatibility;
  try {
    compatibility = JournalWordCompatibility.inspect(bytes);
  } catch (error) {
    debugPrint('Word compatibility inspection unavailable: $error');
  }
  return confirmJournalWordImport(
    context,
    filename,
    compatibility: compatibility,
  );
}

/// A generic DOCX is converted into Journal's editable document model.
/// Keep its original file separate until the user deliberately saves a copy.
Future<bool> confirmJournalWordImport(
  BuildContext context,
  String filename, {
  JournalWordCompatibility? compatibility,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Open an editable Word copy?'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Journal will convert “$filename” into an editable copy.'),
                const SizedBox(height: 10),
                if (compatibility?.detected.isNotEmpty ?? false) ...[
                  const Text(
                    'Detected Word features to review after conversion:',
                  ),
                  const SizedBox(height: 5),
                  for (final feature in compatibility!.detected)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 3),
                      child: Text('• $feature'),
                    ),
                  const SizedBox(height: 10),
                ],
                const Text(
                  'Some Word styles, page layout, comments, and tracked '
                  'changes may not carry over. The original DOCX will stay '
                  'untouched. Review the editable copy before saving it. '
                  'To create an edited Word file, choose Save As… and Word (.docx).',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Open copy'),
          ),
        ],
      ),
    ) ??
    false;
