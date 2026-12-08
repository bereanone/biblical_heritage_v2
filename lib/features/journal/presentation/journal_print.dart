import 'dart:io';

import 'package:flutter/services.dart';

import '../data/journal_document_export.dart';
import '../data/journal_export.dart';
import '../data/journal_fonts.dart';
import '../data/journal_pdf_html.dart';
import '../data/journal_repository.dart';

const _print = MethodChannel('studybible/journal_print');
const _files = MethodChannel('studybible/journal_files');

/// Prints a Journal document laid out as [html]. The Mac prints the page
/// itself; phones and tablets print the same PDF the Journal exports.
/// [stillShowing] is checked after each slow step.
Future<void> journalPrint(
  JournalDocument note,
  String html, {
  required bool Function() stillShowing,
}) async {
  if (Platform.isMacOS) {
    final printable = await journalHtmlWithDecorativeFonts(
      journalPdfHtml(html),
    );
    if (!stillShowing()) return;
    await _print.invokeMethod<void>('printHtml', {
      'html': printable,
      'title': note.title,
      ...note.pageSetup.printArguments,
      if (html.contains('data-journal-pages="true"')) ...{
        'pageWidth': note.pageSetup.width,
        'pageHeight': note.pageSetup.height,
        'pageMargin': 0.0,
      },
      if (journalNeedsWebLayout(html)) 'webLayout': 'true',
    });
    return;
  }
  final pdf = await JournalExportFormat.pdf.render(
    html,
    title: note.title,
    pageSetup: note.pageSetup,
  );
  if (!stillShowing()) return;
  await (Platform.isIOS ? _files : _print).invokeMethod<void>('printPdf', {
    'bytes': pdf,
    'title': note.title,
  });
}
