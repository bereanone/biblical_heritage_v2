import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'journal_document_file.dart';
import 'journal_file_locations.dart';
import 'journal_html_file.dart';
import 'journal_rtf_reader.dart';
import 'journal_text_file.dart';
import 'journal_word_file.dart';

Future<({File file, String name})?> pickJournalImportFile({
  required bool pdfOnly,
  required bool wordAndPdfOnly,
}) async {
  final result = await FilePicker.platform.pickFiles(
    dialogTitle: 'Open Journal from Files',
    initialDirectory: await JournalFileLocations.pickerDirectory(opening: true),
    type: FileType.custom,
    allowedExtensions: pdfOnly
        ? const ['pdf']
        : [
            'docx',
            'html',
            'htm',
            'rtf',
            'txt',
            if (!wordAndPdfOnly) ...['json', 'journal'],
            if (Platform.isAndroid) 'pdf',
          ],
    withData: false,
  );
  final selected = result?.files.single;
  final path = selected?.path;
  return path == null ? null : (file: File(path), name: selected!.name);
}

Future<void> checkJournalImportSize(
  File file,
  String name, {
  required bool isWord,
  Uint8List? wordBytes,
}) async {
  final lower = name.toLowerCase();
  final isHtml = RegExp(r'\.html?$').hasMatch(lower);
  final maxBytes = isHtml
      ? JournalHtmlFile.maxBytes
      : lower.endsWith('.rtf')
      ? JournalRtfFile.maxBytes
      : lower.endsWith('.txt')
      ? JournalTextFile.maxBytes
      : isWord
      ? JournalWordFile.maxBytes
      : JournalDocumentFile.maxBytes;
  if ((wordBytes?.length ?? await file.length()) > maxBytes) {
    throw const FormatException('This document is too large to open.');
  }
}

Future<JournalDocumentFile> decodeJournalImportFile(
  File file,
  String name, {
  required bool isWord,
  Uint8List? wordBytes,
}) async => (await decodeJournalImportFileWithConversion(
  file,
  name,
  isWord: isWord,
  wordBytes: wordBytes,
)).document;

Future<({JournalDocumentFile document, bool converted})>
decodeJournalImportFileWithConversion(
  File file,
  String name, {
  required bool isWord,
  Uint8List? wordBytes,
}) async {
  await checkJournalImportSize(
    file,
    name,
    isWord: isWord,
    wordBytes: wordBytes,
  );
  if (isWord) {
    return JournalWordFile.decodeWithConversion(
      wordBytes ?? await file.readAsBytes(),
      filenameTitle: name.substring(0, name.length - '.docx'.length),
    );
  }
  final lower = name.toLowerCase();
  final stem = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
  if (lower.endsWith('.rtf')) {
    return (
      document: JournalRtfFile.decode(
        wordBytes ?? await file.readAsBytes(),
        filenameTitle: stem,
      ),
      converted: false,
    );
  }
  if (lower.endsWith('.txt')) {
    return (
      document: JournalTextFile.decode(
        wordBytes ?? await file.readAsBytes(),
        filenameTitle: stem,
      ),
      converted: false,
    );
  }
  final isHtml = RegExp(r'\.html?$').hasMatch(lower);
  final document = isHtml
      ? JournalHtmlFile.decode(
          wordBytes ?? await file.readAsBytes(),
          filenameTitle: name.replaceFirst(
            RegExp(r'\.html?$', caseSensitive: false),
            '',
          ),
        )
      : JournalDocumentFile.decode(await file.readAsString());
  return (document: document, converted: false);
}
