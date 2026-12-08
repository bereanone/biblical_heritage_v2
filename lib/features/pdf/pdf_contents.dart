import 'package:pdfrx/pdfrx.dart';

/// Use the PDF outline when present. Otherwise expose the destinations already
/// authored into linked contents pages; never infer headings from body prose.
Future<List<PdfOutlineNode>> loadPdfContents(PdfDocument document) async {
  final outline = await document.loadOutline();
  if (outline.isNotEmpty) return outline;
  // The viewer initially supplies placeholder page objects. Wait until their
  // metadata is loaded before retaining pages for text/link extraction.
  await document.loadPagesProgressively();
  final nodes = <PdfOutlineNode>[];
  var inContents = false;
  for (final page in document.pages.take(8)) {
    final text = await page.loadText();
    if (text == null) continue;
    final heading = RegExp(
      r'\b(?:contents|table of contents)\b',
      caseSensitive: false,
    ).hasMatch(text.fullText.substring(0, text.fullText.length.clamp(0, 160)));
    if (!heading && !inContents) continue;
    final links = await page.loadLinks(enableAutoLinkDetection: false);
    final internal = links.where((link) => link.dest != null).toList();
    if (internal.length < 3) {
      if (inContents) break;
      continue;
    }
    inContents = true;
    for (final link in internal) {
      final title = pdfLinkLabel(text, link);
      if (title.isEmpty) continue;
      if (nodes.any((node) => node.title == title && node.dest == link.dest)) {
        continue;
      }
      nodes.add(
        PdfOutlineNode(title: title, dest: link.dest, children: const []),
      );
    }
  }
  return nodes;
}

String pdfLinkLabel(PdfPageRawText text, PdfLink link) {
  final label = StringBuffer();
  final count = text.fullText.length < text.charRects.length
      ? text.fullText.length
      : text.charRects.length;
  for (var i = 0; i < count; i++) {
    final box = text.charRects[i];
    if (link.rects.any((rect) => rect.containsPoint(box.center, margin: 0.5))) {
      label.write(text.fullText[i]);
    }
  }
  return label.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
