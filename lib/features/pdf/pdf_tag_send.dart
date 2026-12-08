import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../journal/presentation/journal_tag_send.dart';

/// "Send to #tag" for text selected in a PDF: the text and its page
/// citation become a note in a #tag list.

/// A quote with its citation line ("— Title, p. 4"), as page HTML.
String pdfQuoteHtml(String quote) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  return quote
      .split(RegExp(r'\n{2,}'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .map((part) => '<p>${escape.convert(part).replaceAll('\n', '<br>')}</p>')
      .join();
}

/// Asks which #tag list to use, then adds [quote] to it.
Future<bool> sendPdfQuoteToTag(
  BuildContext context,
  String quote, {
  String? title,
}) => sendToJournalTag(
  context,
  html: pdfQuoteHtml(quote),
  title: title,
  what: 'the quote',
);

/// Selected PDF text as a quotation: its lines, then "— Title, p. 4".
/// Null when nothing readable is selected.
String? pdfCitedQuote(List<PdfPageTextRange> ranges, String title) {
  final text = ranges
      .map((range) => range.text.trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
  if (text.isEmpty) return null;
  final first = ranges.first.pageNumber;
  final last = ranges.last.pageNumber;
  final pages = first == last ? 'p. $first' : 'pp. $first–$last';
  return '$text\n— $title, $pages';
}

/// A selection menu item that reads the selection as a quotation, closes
/// the menu and hands the quotation to [use].
ContextMenuButtonItem pdfQuoteMenuItem(
  String label,
  Future<String?> Function() quote,
  PdfViewerContextMenuBuilderParams selection,
  void Function(String quote) use,
) => ContextMenuButtonItem(
  label: label,
  onPressed: () async {
    final text = await quote();
    if (text == null) return;
    selection.dismissContextMenu();
    use(text);
  },
);
