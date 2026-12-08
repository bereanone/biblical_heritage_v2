import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docx_creator/docx_creator.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'journal_document_export.dart';
import 'journal_document_file.dart';
import 'journal_drop_cap.dart';
import 'journal_page_setup.dart';
import 'journal_word_digest.dart';
import 'journal_word_page_text.dart';

/// Standard DOCX content with optional Journal metadata in an Open XML part.
class JournalWordFile {
  static const maxBytes = 20 * 1024 * 1024;
  static const _maxExpandedBytes = 64 * 1024 * 1024;
  static const _metadataPath = 'customXml/biblicalHeritageJournal.xml';
  static const _documentPath = 'word/document.xml';
  static const _relationshipsPath = 'word/_rels/document.xml.rels';
  static const _journalNamespace = 'urn:biblical-heritage:journal:1';
  static const _customXmlRelationship =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/customXml';

  static Future<Uint8List> encode(JournalDocumentFile note) async {
    final source = note.encode();
    if (utf8.encode(source).length > JournalDocumentFile.maxBytes) {
      throw const FormatException('This note is too large to save.');
    }
    final bytes = await JournalExportFormat.word.render(
      normalizeJournalDropCaps(note.html),
      title: note.title,
      pageSetup: note.pageSetup,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final relationships = _xml(archive, _relationshipsPath)!;
    relationships.rootElement.children.add(
      XmlElement(const XmlName.parts('Relationship'), [
        XmlAttribute(const XmlName.parts('Id'), 'rIdBiblicalHeritageJournal'),
        XmlAttribute(const XmlName.parts('Type'), _customXmlRelationship),
        XmlAttribute(const XmlName.parts('Target'), '../$_metadataPath'),
      ]),
    );
    _writePart(archive, _relationshipsPath, relationships.toXmlString());
    final builder = XmlBuilder();
    builder.element(
      'journal',
      namespaceUri: _journalNamespace,
      namespaceUris: {null: _journalNamespace},
      attributes: {'wordDigest': journalWordDigest(archive)},
      nest: source,
    );
    _writePart(archive, _metadataPath, builder.buildDocument().toXmlString());
    final output = ZipEncoder().encodeBytes(archive);
    if (output.length > maxBytes) {
      throw const FormatException('This Word document is too large to save.');
    }
    return output;
  }

  static Future<JournalDocumentFile> decode(
    Uint8List bytes, {
    required String filenameTitle,
  }) async => (await decodeWithConversion(
    bytes,
    filenameTitle: filenameTitle,
  )).document;

  /// A converted Word file must be opened as a copy: exporting it again may
  /// discard Word features that Journal does not model.
  static Future<({JournalDocumentFile document, bool converted})>
  decodeWithConversion(Uint8List bytes, {required String filenameTitle}) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('This Word document is too large to open.');
    }
    final archive = ZipDecoder().decodeBytes(bytes);
    var expandedBytes = 0;
    for (final part in archive) {
      expandedBytes += part.size;
      if (expandedBytes > _maxExpandedBytes) {
        throw const FormatException('This Word document is too large to open.');
      }
    }
    if (archive.findFile(_documentPath) == null) {
      throw const FormatException('Choose a Word document (.docx).');
    }

    final metadata = _readMetadata(archive);
    // Use the original editor formatting only while the Word content matches.
    // Once Word has changed the document, its edited content takes precedence.
    final saved = _matchingNote(archive, metadata);
    if (saved != null) return (document: saved, converted: false);
    final document = await DocxReader.loadFromBytes(_readerBytes(bytes));
    final fragment = html.parse(HtmlExporter().export(document)).body!;
    _mapWordNotes(fragment);
    for (final contents in fragment.querySelectorAll('nav.toc').toList()) {
      contents.replaceWith(
        dom.Element.tag('div')..attributes['data-journal-toc'] = 'true',
      );
    }
    final dropCaps = document.elements.whereType<DocxDropCap>().iterator;
    for (final span in fragment.querySelectorAll('span.drop-cap')) {
      span.attributes[journalDropCapText] = 'start';
      if (!dropCaps.moveNext()) continue;
      final cap = dropCaps.current;
      if (cap.fontSize case final points?) {
        span.attributes['style'] = 'font-size: ${points}pt';
      }
      if (const {'Explora', 'Almendra Display'}.contains(cap.fontFamily)) {
        span.attributes['data-journal-drop-cap-font'] = cap.fontFamily!;
      }
    }
    return (
      document: JournalDocumentFile(
        title: metadata?.note.title ?? filenameTitle,
        html: JournalDocumentFile.cleanHtml(fragment.innerHtml),
        links: metadata?.note.links ?? const [],
        annotations: metadata?.note.annotations ?? const [],
        pageSetup: importWordPageText(
          document.section,
          _readPageSetup(document.section, metadata?.note.pageSetup),
        ),
      ),
      converted: true,
    );
  }

  static JournalDocumentFile? _matchingNote(
    Archive archive,
    ({JournalDocumentFile note, String? digest})? metadata,
  ) {
    final digest = metadata?.digest;
    if (digest == null || !journalWordDigestMatches(archive, digest))
      return null;
    return metadata!.note;
  }

  // The reader treats a run containing a tab or break as only that control,
  // discarding any text in the same run. Split mixed runs in a temporary copy;
  // preserve the source archive for metadata digests and external save history.
  static Uint8List _readerBytes(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    var changed = false;
    for (final part in archive.files.toList()) {
      if (!RegExp(
        r'^word/(?:document|footnotes|endnotes|header\d+|footer\d+)\.xml$',
      ).hasMatch(part.name))
        continue;
      final xml = XmlDocument.parse(utf8.decode(part.content));
      var partChanged = false;
      for (final run in xml.findAllElements('w:r').toList()) {
        final content = run.childElements
            .where((node) => node.name.local != 'rPr')
            .toList();
        if (content.length < 2 ||
            !content.any((node) => node.name.local == 't'))
          continue;
        final properties = run.getElement('w:rPr');
        final parent = run.parent!;
        final index = parent.children.indexOf(run);
        final pieces = [
          for (final node in content)
            run.copy()
              ..children.clear()
              ..children.addAll([
                if (properties != null) properties.copy(),
                node.copy(),
              ]),
        ];
        parent.children.replaceRange(index, index + 1, pieces);
        partChanged = true;
      }
      if (partChanged) {
        _writePart(archive, part.name, xml.toXmlString());
        changed = true;
      }
    }
    return changed ? ZipEncoder().encodeBytes(archive) : bytes;
  }

  static void _mapWordNotes(dom.Element fragment) {
    // HtmlExporter emits the reference IDs and their definitions separately.
    final definitions = fragment.children.lastOrNull;
    if (definitions == null ||
        definitions.localName != 'section' ||
        !definitions.classes.contains('notes')) {
      return;
    }
    final items = {
      for (final node in definitions.querySelectorAll('li[id]')) node.id: node,
    };
    final linked = <dom.Element>{};
    var hasEndnotes = false;
    for (final link in fragment.querySelectorAll('sup[id] > a[href]')) {
      final marker = link.parent!;
      final href = link.attributes['href']!;
      final match = RegExp(r'^#(fn|en)-(\d+)$').firstMatch(href);
      if (match == null || marker.id != '${match[1]}-ref-${match[2]}') {
        continue;
      }
      final item = items[href.substring(1)];
      if (item == null) continue;
      final text = _wordNoteText(item, '#${marker.id}');
      if (text.isEmpty) continue;
      final isEndnote = match[1] == 'en';
      marker.attributes['data-journal-note'] = isEndnote
          ? 'endnote'
          : 'footnote';
      marker.attributes['data-journal-note-text'] = text;
      marker.nodes.clear();
      linked.add(item);
      hasEndnotes |= isEndnote;
    }
    for (final item in linked) {
      item.remove();
    }
    if (linked.isNotEmpty && definitions.querySelector('li') == null) {
      final separator = definitions.previousElementSibling;
      if (separator?.localName == 'hr') separator!.remove();
      definitions.remove();
    }
    if (!hasEndnotes) return;
    for (final heading in fragment.children.where((e) => e.localName == 'h1')) {
      heading.attributes['data-journal-section'] = 'true';
    }
  }

  static String _wordNoteText(dom.Element item, String backlink) {
    final result = StringBuffer();
    void append(dom.Node node) {
      if (node is dom.Text) result.write(node.data);
      if (node is! dom.Element || node.attributes['href'] == backlink) return;
      for (final child in node.nodes) {
        append(child);
      }
      if (const {'br', 'p', 'li', 'tr'}.contains(node.localName)) {
        result.writeln();
      }
    }

    append(item);
    return result.toString().trim();
  }

  static JournalPageSetup _readPageSetup(
    DocxSectionDef? section,
    JournalPageSetup? original,
  ) {
    if (section == null) return original ?? const JournalPageSetup();
    final paper = switch (section.pageSize) {
      DocxPageSize.letter => JournalPaper.letter,
      DocxPageSize.a4 => JournalPaper.a4,
      DocxPageSize.legal => JournalPaper.legal,
      DocxPageSize.custom
          when (section.customWidth == 12240 &&
                  section.customHeight == 20160) ||
              (section.customWidth == 20160 && section.customHeight == 12240) =>
        JournalPaper.legal,
      _ => null,
    };
    if (paper == null) return original ?? const JournalPageSetup();
    final landscape = section.orientation == DocxPageOrientation.landscape;
    final edges = (
      left: section.marginLeft / 20,
      right: section.marginRight / 20,
      top: section.marginTop / 20,
      bottom: section.marginBottom / 20,
    );
    if (original?.edges == edges &&
        original?.paper == paper &&
        original?.landscape == landscape)
      return original!;
    final sizes = {
      section.marginTop,
      section.marginRight,
      section.marginBottom,
      section.marginLeft,
    };
    final margin = sizes.length == 1 ? sizes.single : null;
    if (original != null &&
        original.edges == null &&
        original.paper == paper &&
        original.landscape == landscape &&
        margin == (original.margins.points ?? 72) * 20) {
      return original;
    }
    final margins =
        JournalMargins.values
            .where(
              (value) => value.points != null && value.points! * 20 == margin,
            )
            .firstOrNull ??
        JournalMargins.automatic;
    return JournalPageSetup(
      paper: paper,
      landscape: landscape,
      margins: margins,
      headerHtml: original?.headerHtml ?? '',
      footerHtml: original?.footerHtml ?? '',
      pageNumbers: original?.pageNumbers ?? JournalPageNumbers.none,
      chapterHeaders: original?.chapterHeaders ?? false,
      hideFirstNumber: original?.hideFirstNumber ?? false,
      hideChapterNumbers: original?.hideChapterNumbers ?? false,
      chapterTitleStyle: original?.chapterTitleStyle ?? emptyPageFieldStyle,
      chapterTitleFormats: original?.chapterTitleFormats ?? const {},
      headerNumberStyle: original?.headerNumberStyle ?? emptyPageFieldStyle,
      footerNumberStyle: original?.footerNumberStyle ?? emptyPageFieldStyle,
      edges:
          margins == JournalMargins.automatic &&
              edges.left + edges.right <=
                  (landscape ? paper.height : paper.width) - 36 &&
              edges.top + edges.bottom <=
                  (landscape ? paper.width : paper.height) - 36
          ? edges
          : null,
    );
  }

  static ({JournalDocumentFile note, String? digest})? _readMetadata(
    Archive archive,
  ) {
    // Word may renumber custom XML parts when it saves a document.
    for (final part in archive) {
      if (!part.isFile ||
          !part.name.startsWith('customXml/') ||
          !part.name.endsWith('.xml') ||
          part.size > _maxExpandedBytes) {
        continue;
      }
      try {
        final root = XmlDocument.parse(utf8.decode(part.content)).rootElement;
        if (root.name.local == 'journal' &&
            root.namespaceUri == _journalNamespace) {
          return (
            note: JournalDocumentFile.decode(root.innerText),
            digest: root.getAttribute('wordDigest'),
          );
        }
      } on FormatException {
        continue;
      } on XmlException {
        continue;
      }
    }
    return null;
  }

  static XmlDocument? _xml(Archive archive, String name) {
    final part = archive.findFile(name);
    return part == null ? null : XmlDocument.parse(utf8.decode(part.content));
  }

  static void _writePart(Archive archive, String name, String content) {
    final old = archive.findFile(name);
    if (old != null) archive.removeFile(old);
    archive.addFile(ArchiveFile.string(name, content));
  }
}
