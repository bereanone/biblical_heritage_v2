import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'journal_tag_bridge.dart';

/// Reads a Journal page as a #tag list: its name and its entries.
///
/// A list inserted from a #tag screen marks its name line
/// (`data-tag-list="#name"`) and the first line of each entry
/// (`data-tag-entry="id:normalized:signature"`). The signature is taken
/// when the list arrives, so an entry whose words and pictures are still
/// the same can be kept exactly as it was when the list is sent back.
/// A page written by hand has no marks: there a blank line or a heading
/// starts a new entry, as in the lists the #tag screens share.

/// The most an entry sent from the Journal may hold, so a #tag entry stays
/// something that reads, shows and is spoken as one card.
const journalTagEntryMaxCharacters = 4000;
const journalTagEntryMaxPictures = 4;
const journalTagEntryMaxTitle = 150;
const journalTagListMaxEntries = 500;

final _listHeader = RegExp(
  r'^\s*(#[^\s(#]+)\s*(?:\(\s*\d+\s+(?:verse|slide|item|entr(?:y|ie))s?\s*\))?\s*$',
  caseSensitive: false,
);
final _imageLine = RegExp(r'^\[Image: .*\]$');

/// Whether [line] is a Bible reference, such as "Romans 5:8" or
/// "1 John 4:7–8", which the #tag screens read as a Bible entry.
bool journalTagLineIsScripture(String line) => RegExp(
  r'^[^—–\-\s][^\n]*?\s+\d+\s*:\s*\d+(?:\s*[-–]\s*\d+)?\s*$',
).hasMatch(line.trim());

/// The reference in a citation line written after a verse, as in
/// "— Colossians 1:16", or null.
String? journalTagCitation(String line) {
  final match = RegExp(r'^[—–-]\s*(.+)$').firstMatch(line.trim());
  final reference = match?.group(1)?.trim();
  return reference != null && journalTagLineIsScripture(reference)
      ? reference
      : null;
}

/// The words and picture count of an entry, reduced to a short fingerprint.
String journalTagEntrySignature(Iterable<String> lines, int pictures) {
  final words = lines
      .map(
        (line) =>
            line.replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
      )
      .where((line) => line.isNotEmpty)
      .join('\n');
  return sha1
      .convert(utf8.encode('$words|$pictures'))
      .toString()
      .substring(0, 12);
}

class JournalTagEntryDraft {
  JournalTagEntryDraft(this.mark, this.start);

  /// The entry's mark, as `id:normalized[:signature]`, or null for an entry
  /// written in the Journal.
  final String? mark;
  final dom.Element? start;
  final List<String> _lines = [];
  final List<JournalTagPicture> pictures = [];
  int images = 0;

  /// The saved entry this one came from.
  ({int id, bool normalized})? get source {
    final parts = (mark ?? '').split(':');
    final id = parts.isEmpty ? null : int.tryParse(parts.first);
    if (id == null || id <= 0 || parts.length < 2) return null;
    return (id: id, normalized: parts[1] == '1');
  }

  String? get _savedSignature {
    final parts = (mark ?? '').split(':');
    return parts.length >= 3 && parts[2].isNotEmpty ? parts[2] : null;
  }

  String get signature => journalTagEntrySignature(_lines, images);

  /// True when the entry's words and pictures are as they arrived.
  bool get unchanged =>
      source != null && _savedSignature != null && _savedSignature == signature;

  /// The entry's lines, without blank lines at either end and without the
  /// "[Image: …]" lines left where a picture could not be included.
  List<String> get lines {
    final kept = _lines
        .map((line) => line.trimRight())
        .where((line) => !_imageLine.hasMatch(line.trim()))
        .toList();
    while (kept.isNotEmpty && kept.first.trim().isEmpty) {
      kept.removeAt(0);
    }
    while (kept.isNotEmpty && kept.last.trim().isEmpty) {
      kept.removeLast();
    }
    return kept;
  }

  bool get isEmpty => lines.isEmpty && images == 0;

  /// The entry's first line, which the #tag screens show as its name.
  String get title => lines.isEmpty ? '' : lines.first.trim();

  /// The line holding the entry's Bible reference: its first line, or a
  /// "— Reference" line after the verse text.
  int? get _referenceLine {
    final lines = this.lines;
    if (lines.isNotEmpty && journalTagLineIsScripture(lines.first)) return 0;
    final cited = lines.indexWhere((line) => journalTagCitation(line) != null);
    return cited < 0 ? null : cited;
  }

  bool get isScripture => _referenceLine != null;

  /// The entry as the #tag screens' list reader expects a Bible entry: the
  /// reference first, then the verse and any note.
  List<String> get scriptureLines {
    final lines = this.lines.where((line) => line.trim().isNotEmpty).toList();
    final index = _referenceLine;
    if (index == null || index == 0) return lines;
    final cited = this.lines[index];
    lines.remove(cited);
    return [journalTagCitation(cited)!, ...lines];
  }

  int get characters => lines.join('\n').length;

  /// What keeps this entry from being sent, or null when it fits.
  String? problem(int number) {
    final name = title.isEmpty
        ? 'Entry $number'
        : 'Entry $number (“${title.length > 40 ? '${title.substring(0, 39)}…' : title}”)';
    if (characters > journalTagEntryMaxCharacters) {
      return '$name has ${_count(characters)} characters; an entry holds up '
          'to ${_count(journalTagEntryMaxCharacters)}. Use Start New Entry '
          'to split it.';
    }
    if (pictures.length > journalTagEntryMaxPictures) {
      return '$name has ${pictures.length} pictures; an entry holds up to '
          '$journalTagEntryMaxPictures.';
    }
    return null;
  }
}

class JournalTagListDraft {
  JournalTagListDraft(this.name, this.entries, this._fragment);

  /// The list's name ("#grace"), when the page names it.
  final String? name;
  final List<JournalTagEntryDraft> entries;
  final dom.DocumentFragment _fragment;

  /// True when the page holds entries that came from a #tag list.
  bool get returning => entries.any((entry) => entry.source != null);

  /// Everything that keeps the list from being sent. Entries kept as they
  /// were ([keepUnchanged]) are not checked again.
  List<String> problems({bool keepUnchanged = false}) => [
    if (entries.length > journalTagListMaxEntries)
      'This page has ${_count(entries.length)} entries; a list sent from the '
          'Journal holds up to $journalTagListMaxEntries.',
    for (final (index, entry) in entries.indexed)
      if (!(keepUnchanged && entry.unchanged)) ?entry.problem(index + 1),
  ];

  /// The page with each arriving entry's signature added to its mark.
  String stamped() {
    for (final entry in entries) {
      final start = entry.start;
      final source = entry.source;
      if (start == null || source == null) continue;
      start.attributes['data-tag-entry'] =
          '${source.id}:${source.normalized ? 1 : 0}:${entry.signature}';
    }
    return _fragment.outerHtml;
  }
}

String _count(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

const _blockTags = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'pre', 'blockquote', //
  'div', 'dt', 'dd', 'figcaption',
};
const _containers = {
  'ul', 'ol', 'dl', 'table', 'thead', 'tbody', 'tfoot', 'section', //
  'article', 'figure', 'header', 'footer', 'main', 'body', 'html',
};

typedef _Block = ({
  dom.Element? element,
  String text,
  List<dom.Element> images,
  bool heading,
});

/// The page split into the blocks a list is read from: paragraphs,
/// headings, list items and table rows.
class _BlockReader {
  final blocks = <_Block>[];

  static bool _wraps(dom.Element element) =>
      _blockTags.contains(element.localName) &&
      element.children.any(
        (child) =>
            _blockTags.contains(child.localName) ||
            _containers.contains(child.localName),
      );

  void walk(dom.Node parent) {
    for (final node in parent.nodes) {
      if (node is dom.Element) {
        final name = node.localName ?? '';
        if (_containers.contains(name) || (name != 'tr' && _wraps(node))) {
          walk(node);
        } else {
          _emit(node);
        }
      } else if (node is dom.Text && node.text.trim().isNotEmpty) {
        blocks.add((
          element: null,
          text: node.text,
          images: const [],
          heading: false,
        ));
      }
    }
  }

  void _emit(dom.Element element) {
    final out = StringBuffer();
    final images = <dom.Element>[];
    _text(element, out, images);
    blocks.add((
      element: element,
      text: out.toString(),
      images: images,
      heading: RegExp(r'^h[1-6]$').hasMatch(element.localName ?? ''),
    ));
  }

  static void _text(dom.Node node, StringBuffer out, List<dom.Element> images) {
    if (node is dom.Text) return out.write(node.text);
    if (node is! dom.Element) return;
    if (node.localName == 'br') return out.write('\n');
    if (node.localName == 'img') return images.add(node);
    for (final (index, child) in node.nodes.indexed) {
      // Table cells are kept apart by tabs.
      if (node.localName == 'tr' && index > 0 && child is dom.Element) {
        out.write('\t');
      }
      _text(child, out, images);
    }
  }
}

List<_Block> _blocks(dom.Node root) => (_BlockReader()..walk(root)).blocks;

/// The list's name and where its entries start: after a block marked
/// `data-tag-list`, or after a "#name (N items)" line opening the page.
({String? name, int first}) _listStart(List<_Block> blocks) {
  final named = blocks.indexWhere(
    (block) => block.element?.attributes['data-tag-list'] != null,
  );
  if (named >= 0) {
    return (
      name: _tagName(blocks[named].element!.attributes['data-tag-list']!),
      first: named + 1,
    );
  }
  final opening = blocks.indexWhere((block) => block.text.trim().isNotEmpty);
  final header = opening < 0
      ? null
      : _listHeader.firstMatch(blocks[opening].text.trim());
  return header == null
      ? (name: null, first: 0)
      : (name: _tagName(header.group(1)!), first: opening + 1);
}

/// Groups blocks into entries. Marked entries start at their mark; on a
/// hand-written page an entry runs until a blank line or a heading.
class _EntryGrouper {
  _EntryGrouper({required this.marked});

  final bool marked;
  final entries = <JournalTagEntryDraft>[];
  JournalTagEntryDraft? _current;

  void add(_Block block) {
    final entry = _entryFor(block);
    if (entry == null) return;
    entry._lines.addAll(block.text.split('\n'));
    for (final image in block.images) {
      entry.images++;
      final picture = journalTagPicture(image.attributes['src'] ?? '');
      if (picture != null) entry.pictures.add(picture);
    }
  }

  JournalTagEntryDraft? _entryFor(_Block block) {
    final mark = block.element?.attributes['data-tag-entry'];
    final blank = block.text.trim().isEmpty && block.images.isEmpty;
    if (marked && mark != null) {
      return _start(
        JournalTagEntryDraft(mark == 'new' ? null : mark, block.element),
      );
    }
    if (marked) {
      return _current ??
          (blank ? null : _start(JournalTagEntryDraft(null, null)));
    }
    if (blank) return _current = null;
    if (_current == null || block.heading) {
      return _start(JournalTagEntryDraft(null, null));
    }
    return _current;
  }

  JournalTagEntryDraft _start(JournalTagEntryDraft entry) {
    entries.add(entry);
    return _current = entry;
  }
}

/// Reads [html] (a whole page or a selection) as a #tag list.
JournalTagListDraft journalReadTagList(String html) {
  final fragment = html_parser.parseFragment(html);
  final blocks = _blocks(fragment);
  final start = _listStart(blocks);
  final rest = blocks.skip(start.first);
  final grouper = _EntryGrouper(
    marked: rest.any(
      (block) => block.element?.attributes['data-tag-entry'] != null,
    ),
  );
  rest.forEach(grouper.add);
  return JournalTagListDraft(
    start.name,
    grouper.entries.where((entry) => !entry.isEmpty).toList(),
    fragment,
  );
}

String? _tagName(String value) {
  final clean = value
      .trim()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceFirst(RegExp(r'^[#\$@]+'), '');
  return clean.isEmpty ? null : '#$clean';
}
