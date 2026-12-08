import 'package:docx_creator/docx_creator.dart';
import 'package:html/parser.dart' as html;

import 'journal_page_setup.dart';

/// Read the actual Word header and footer after conversion. Metadata from an
/// earlier Journal save may describe content that Word has since changed.
JournalPageSetup importWordPageText(
  DocxSectionDef? section,
  JournalPageSetup layout,
) => JournalPageSetup.fromJson({
  ...layout.toJson(),
  'header_html': _blocksHtml(section?.header?.children),
  'footer_html': _blocksHtml(section?.footer?.children),
});

String _blocksHtml(List<DocxBlock>? blocks) {
  if (blocks == null || blocks.isEmpty) return '';
  final builder = DocxDocumentBuilder();
  for (final block in blocks) {
    builder.add(block);
  }
  return html
          .parse(HtmlExporter().export(builder.build()))
          .body
          ?.innerHtml
          .trim() ??
      '';
}
