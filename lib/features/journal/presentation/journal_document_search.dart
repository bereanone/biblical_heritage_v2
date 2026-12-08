import 'package:characters/characters.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../data/journal_repository.dart';

final _whitespace = RegExp(r'\s+', unicode: true);
// JournalRepository._insertDocument prefixes its random ID with epoch µs.
final _generatedId = RegExp(r'^(-?\d{1,18})-\d{1,10}$');

class JournalDocumentSearchEntry {
  JournalDocumentSearchEntry(this.note);

  final JournalDocument note;
  String get title => note.title.trim().isEmpty ? 'Untitled note' : note.title;
  String? get fileName => note.originalFileName;
  String get displayName => fileName ?? title;
  String get fileType {
    final name = fileName?.toLowerCase() ?? '';
    if (name.endsWith('.docx')) return 'Word (.docx)';
    if (name.endsWith('.html') || name.endsWith('.htm')) return 'HTML';
    if (name.endsWith('.pdf')) return 'PDF';
    if (name.endsWith('.rtf')) return 'Rich Text (.rtf)';
    if (name.endsWith('.txt')) return 'Plain text (.txt)';
    return fileName == null ? 'Not yet saved as a file' : 'Linked file';
  }

  /// Short format name shown on each row of the documents window.
  String get kindLabel {
    final name = fileName?.toLowerCase() ?? '';
    if (name.endsWith('.docx')) return 'Word';
    if (name.endsWith('.html') || name.endsWith('.htm')) return 'HTML';
    if (name.endsWith('.pdf')) return 'PDF';
    if (name.endsWith('.rtf')) return 'RTF';
    if (name.endsWith('.txt')) return 'Text';
    return fileName == null ? 'Journal' : 'File';
  }

  bool get showNoteTitle {
    final name = fileName;
    if (name == null) return false;
    final stem = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return title != name && title != stem;
  }

  late final String body = _documentText(note.html);

  /// The document text without a leading copy of its own name, so the row's
  /// preview starts at the first real sentence instead of repeating the title.
  late final String previewText = _withoutLeadingName(body, [
    title,
    if (fileName case final name?) ...[
      name,
      name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
    ],
  ]);

  late final int? _createdMicros = int.tryParse(
    _generatedId.firstMatch(note.id)?.group(1) ?? '',
  );
  bool get hasCreationDate => _createdMicros != null;
  late final DateTime _timestamp = hasCreationDate
      ? DateTime.fromMicrosecondsSinceEpoch(_createdMicros!)
      : DateTime.fromMillisecondsSinceEpoch(note.updated);
  late final DateTime day = DateTime(
    _timestamp.year,
    _timestamp.month,
    _timestamp.day,
  );
  DateTime? get created => hasCreationDate ? _timestamp : null;

  /// When the document was last changed, as Word and Pages list it.
  late final DateTime modified = DateTime.fromMillisecondsSinceEpoch(
    note.updated,
  );
  late final DateTime modifiedDay = DateTime(
    modified.year,
    modified.month,
    modified.day,
  );
}

final _leadingSeparators = RegExp(r'^[\s:;,.|·•\-–—]+');

String _withoutLeadingName(String body, List<String> names) {
  final lower = body.toLowerCase();
  final candidates = names.map((name) => name.trim()).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final name in candidates) {
    if (name.isEmpty || !lower.startsWith(name.toLowerCase())) continue;
    final rest = body
        .substring(name.length)
        .replaceFirst(_leadingSeparators, '');
    return rest.isEmpty ? body : rest;
  }
  return body;
}

class JournalDocumentQuery {
  JournalDocumentQuery(String text)
    : _terms = text
          .trim()
          .split(_whitespace)
          .where((word) => word.isNotEmpty)
          .map(
            (word) => RegExp(
              RegExp.escape(word),
              caseSensitive: false,
              unicode: true,
            ),
          )
          .toList();

  final List<RegExp> _terms;
  bool get isEmpty => _terms.isEmpty;

  bool matches(JournalDocumentSearchEntry entry) => _terms.every(
    (term) =>
        term.hasMatch(entry.title) ||
        term.hasMatch(entry.fileName ?? '') ||
        term.hasMatch(entry.body),
  );

  bool matchesFileName(String name) =>
      _terms.every((term) => term.hasMatch(name));

  String preview(
    JournalDocumentSearchEntry entry, {
    required bool locateMatch,
  }) {
    final body = entry.previewText;
    final match = locateMatch
        ? _terms.map((term) => term.firstMatch(body)).nonNulls.firstOrNull
        : null;
    var start = 0;
    if (match != null && match.start > 50) {
      final boundary = body.lastIndexOf(' ', match.start - 30) + 1;
      start = boundary >= match.start - 60 ? boundary : match.start;
    }
    final excerpt = body.substring(start).characters.take(190).toString();
    return '${start == 0 ? '' : '…'}$excerpt'
        '${start + excerpt.length == body.length ? '' : '…'}';
  }
}

String _documentText(String source) {
  final fragment = html.parseFragment(source);
  final text = StringBuffer();

  void append(dom.Node node) {
    if (node is dom.Text) {
      text.write(node.data);
      return;
    }
    if (node is! dom.Element ||
        const {'script', 'style', 'template'}.contains(node.localName) ||
        node.attributes.containsKey('hidden')) {
      return;
    }
    final separatesText = const {
      'address',
      'article',
      'aside',
      'blockquote',
      'br',
      'dd',
      'div',
      'dl',
      'dt',
      'figure',
      'figcaption',
      'footer',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'header',
      'hr',
      'li',
      'main',
      'ol',
      'p',
      'pre',
      'section',
      'td',
      'th',
      'tr',
      'ul',
    }.contains(node.localName);
    if (separatesText) text.write(' ');
    node.nodes.forEach(append);
    if (separatesText) text.write(' ');
  }

  fragment.nodes.forEach(append);
  return text.toString().replaceAll(_whitespace, ' ').trim();
}
