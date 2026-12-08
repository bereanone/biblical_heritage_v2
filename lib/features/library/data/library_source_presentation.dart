import '../../reader/data/commentary_research_library_service.dart';
import 'library_document_models.dart';
import 'optional_book_companions.dart';

/// App-owned locator; the published parent and all later source codes survive.
class LibraryContinuationLocator {
  LibraryContinuationLocator(this.publishedParent, this.index) {
    if (!RegExp(r'^[A-Za-z0-9_-]+\s+\d+\.\d+$').hasMatch(publishedParent) ||
        index < 1) {
      throw ArgumentError(
        'A continuation needs a published parent and positive index',
      );
    }
  }
  final String publishedParent;
  final int index;
  String get code => '$publishedParent.$index';
  String get origin => 'studybible_continuation';
  String? visibleCode(bool visible) => visible ? code : null;
}

bool _verifiedWorSection(String? hash, String? href) =>
    OptionalBookCompanions.matchesWorAudio(hash) &&
    (href ?? '')
        .replaceAll('\\', '/')
        .split('#')
        .first
        .toLowerCase()
        .endsWith('oebps/content26.xhtml');

// Visually checked in the April 2, 1896 original, printed page 2.
const _worRunInHeads = [
  'An Important Question.',
  'The Reason Why.',
  'Where Christ Touches Us.',
  'Baptized into His Death.',
  'A New Life.',
];

String? _runInHead(String text) {
  for (final head in _worRunInHeads) {
    if (text.startsWith('$head-') || text.startsWith('$head—')) return head;
  }
  return null;
}

LibraryContinuationLocator? _continuation(String text, bool heading) =>
    heading && text.trim() == 'Union with Christ'
    ? LibraryContinuationLocator('WOR 101.1', 1)
    : null;

String? libraryContinuationDisplayCode({
  required Map<String, Object?> metadata,
  required bool visible,
}) {
  if (!visible || metadata['reference_origin'] != 'studybible_continuation')
    return null;
  final parent = metadata['published_parent_reference'];
  final index = metadata['continuation_index'];
  if (parent is! String || index is! int) return null;
  try {
    return LibraryContinuationLocator(parent, index).code;
  } on ArgumentError {
    return null;
  }
}

String? libraryEpubContinuationDisplayCode(LibraryBookBlock block) =>
    (block.className ?? '')
            .split(RegExp(r'\s+'))
            .contains('studybible-continuation') &&
        block.isHeading &&
        block.text.trim() == 'Union with Christ'
    ? LibraryContinuationLocator('WOR 101.1', 1).code
    : null;

/// Presentation only: no plain text, anchors, ordering, or speech coordinates change.
LibraryBookSection librarySourcePresentationSection(
  LibraryBookSection section, {
  required String? sourceHash,
}) {
  if (!_verifiedWorSection(sourceHash, section.entryName)) return section;
  final blocks = <LibraryBookBlock>[];
  var changed = false;
  for (final block in section.blocks) {
    final continuation = _continuation(block.text, block.isHeading);
    final head = block.kind == 'paragraph' ? _runInHead(block.text) : null;
    var html = block.html;
    if (head != null && !html.contains('<strong>$head</strong>')) {
      final at = html.indexOf(head);
      if (at >= 0)
        html = html.replaceRange(
          at,
          at + head.length,
          '<strong>$head</strong>',
        );
    }
    if (html == block.html && continuation == null) {
      blocks.add(block);
      continue;
    }
    changed = true;
    final classes = (block.className ?? '')
        .split(RegExp(r'\s+'))
        .where((x) => x.isNotEmpty)
        .toSet();
    if (continuation != null)
      classes.addAll(['center', 'studybible-continuation']);
    blocks.add(
      LibraryBookBlock(
        html: html,
        text: block.text,
        kind: block.kind,
        sourceTag: block.sourceTag,
        className: classes.join(' '),
        headingLevel: block.headingLevel,
        anchorId: block.anchorId,
        bodyOrder: block.bodyOrder,
        referenceCode: block.referenceCode,
      ),
    );
  }
  return changed
      ? LibraryBookSection(
          entryName: section.entryName,
          title: section.title,
          paragraphs: section.paragraphs,
          blocks: List.unmodifiable(blocks),
          spineIndex: section.spineIndex,
        )
      : section;
}

LibraryDocumentBlock librarySourcePresentationBlock(
  LibraryDocumentBlock block, {
  required String? sourceHash,
}) {
  if (!_verifiedWorSection(sourceHash, block.sourceHref)) return block;
  final continuation = _continuation(block.plainText, block.isHeading);
  final head = block.blockType == LibraryDocumentBlockType.paragraph
      ? _runInHead(block.plainText)
      : null;
  if (head == null && continuation == null) return block;
  final formatted = block.formatted;
  final nodes = <Map<String, Object?>>[];
  var offset = 0;
  for (final node in formatted.nodes) {
    final text = node['text'];
    if (head == null || text is! String || node['type'] != 'text') {
      nodes.add(node);
      if (node['type'] == 'line_break')
        offset++;
      else if (text is String)
        offset += text.length;
      continue;
    }
    final length = (head.length - offset).clamp(0, text.length).toInt();
    if (length > 0) {
      final marks = {
        ...(node['marks'] as List? ?? const []).cast<String>(),
        'bold',
      };
      nodes.add({
        ...node,
        'text': text.substring(0, length),
        'marks': marks.toList(),
      });
    }
    if (length < text.length)
      nodes.add({...node, 'text': text.substring(length)});
    offset += text.length;
  }
  final metadata = <String, Object?>{...formatted.metadata};
  if (continuation != null)
    metadata.addAll({
      'reference_origin': continuation.origin,
      'published_parent_reference': continuation.publishedParent,
      'continuation_index': continuation.index,
    });
  return LibraryDocumentBlock(
    id: block.id,
    libraryItemId: block.libraryItemId,
    sectionId: block.sectionId,
    displayOrder: block.displayOrder,
    blockType: block.blockType,
    plainText: block.plainText,
    contentHash: block.contentHash,
    sourceRefcode: block.sourceRefcode,
    sourceHref: block.sourceHref,
    sourceAnchor: block.sourceAnchor,
    formattedContent: LibraryFormattedContent(
      nodes: nodes,
      alignment: continuation == null ? formatted.alignment : 'center',
      metadata: metadata,
    ).toJson(),
  );
}
