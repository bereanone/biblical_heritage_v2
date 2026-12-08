import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Features in a DOCX that need manual review after Journal conversion.
/// Detection does not mean that every listed item was lost.
class JournalWordCompatibility {
  const JournalWordCompatibility(this.detected);

  final List<String> detected;

  static JournalWordCompatibility inspect(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final part = archive.findFile('word/document.xml');
    if (part == null) return const JournalWordCompatibility([]);
    final elements = XmlDocument.parse(
      utf8.decode(part.content),
    ).descendants.whereType<XmlElement>().toList();
    final names = elements.map((element) => element.name.local).toSet();
    final flags = <String, bool>{
      'Comments and their anchors': _hasComments(archive, names),
      'Tracked additions, deletions, or moves': _hasTrackedChanges(names),
      'Multiple section layouts': _hasMultipleSections(elements),
      'Multi-column text': _hasColumns(elements),
      'Word text boxes': names.contains('txbxContent'),
      'Named bookmarks': _hasBookmarks(elements),
      'Cross-references, numbered fields, or citations': _hasReferenceFields(
        elements,
      ),
      'Charts or embedded objects': _hasEmbeddedObjects(archive, names),
      'Document-specific Word styles': _hasCustomStyles(archive, elements),
    };
    return JournalWordCompatibility(
      List.unmodifiable([
        for (final entry in flags.entries)
          if (entry.value) entry.key,
      ]),
    );
  }
}

String? _attribute(XmlElement element, String name) {
  for (final item in element.attributes) {
    if (item.name.local == name) return item.value;
  }
  return null;
}

bool _hasComments(Archive archive, Set<String> names) =>
    archive.findFile('word/comments.xml') != null ||
    names.contains('commentRangeStart') ||
    names.contains('commentReference');

bool _hasTrackedChanges(Set<String> names) =>
    const {'ins', 'del', 'moveFrom', 'moveTo'}.any(names.contains);

bool _hasMultipleSections(List<XmlElement> elements) =>
    elements.where((element) => element.name.local == 'sectPr').length > 1;

bool _hasColumns(List<XmlElement> elements) => elements.any(
  (element) =>
      element.name.local == 'cols' &&
      (int.tryParse(_attribute(element, 'num') ?? '') ?? 1) > 1,
);

bool _hasBookmarks(List<XmlElement> elements) => elements.any(
  (element) =>
      element.name.local == 'bookmarkStart' &&
      !(_attribute(element, 'name') ?? '').startsWith('_'),
);

bool _hasReferenceFields(List<XmlElement> elements) {
  final fields = elements
      .where((element) => element.name.local == 'instrText')
      .map((element) => element.innerText)
      .join(' ');
  return RegExp(
    r'\b(?:REF|PAGEREF|SEQ|CITATION|BIBLIOGRAPHY)\b',
    caseSensitive: false,
  ).hasMatch(fields);
}

bool _hasEmbeddedObjects(Archive archive, Set<String> names) =>
    names.contains('oleObject') ||
    archive.files.any(
      (part) =>
          part.name.startsWith('word/charts/') ||
          part.name.startsWith('word/embeddings/'),
    );

bool _hasCustomStyles(Archive archive, List<XmlElement> elements) {
  final used = elements
      .where(
        (element) => const {'pStyle', 'rStyle'}.contains(element.name.local),
      )
      .map((element) => _attribute(element, 'val'))
      .whereType<String>()
      .toSet();
  final part = archive.findFile('word/styles.xml');
  if (used.isEmpty || part == null) return false;
  final styles = XmlDocument.parse(utf8.decode(part.content));
  return styles.descendants.whereType<XmlElement>().any(
    (element) =>
        element.name.local == 'style' &&
        _attribute(element, 'customStyle') == '1' &&
        used.contains(_attribute(element, 'styleId')),
  );
}
