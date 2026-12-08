import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'journal_document_file.dart';

/// Plain text (.txt): words and line breaks only, as in every other app.
class JournalTextFile {
  static const maxBytes = 5 * 1024 * 1024;

  static JournalDocumentFile decode(
    Uint8List bytes, {
    required String filenameTitle,
  }) {
    if (bytes.length > maxBytes) {
      throw const FormatException('This text file is too large to open.');
    }
    final text = journalDecodeText(bytes);
    if (text.trim().isEmpty) {
      throw const FormatException('This text file is empty.');
    }
    final html = journalTextToHtml(text);
    if (utf8.encode(html).length > JournalDocumentFile.maxBytes) {
      throw const FormatException(
        'This text file has too much content for one Journal document.',
      );
    }
    return JournalDocumentFile(
      title: filenameTitle,
      html: html,
      links: const [],
      annotations: const [],
    );
  }
}

/// Reads text saved as UTF-8 or UTF-16 (with a byte order mark), falling
/// back to Windows Latin for older files.
String journalDecodeText(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _utf16(bytes.sublist(2), littleEndian: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _utf16(bytes.sublist(2), littleEndian: false);
  }
  try {
    return utf8.decode(bytes).replaceFirst(String.fromCharCode(0xFEFF), '');
  } on FormatException {
    return latin1.decode(bytes);
  }
}

String _utf16(Uint8List bytes, {required bool littleEndian}) {
  final units = [
    for (var i = 0; i + 1 < bytes.length; i += 2)
      littleEndian
          ? bytes[i] | bytes[i + 1] << 8
          : bytes[i] << 8 | bytes[i + 1],
  ];
  return String.fromCharCodes(units);
}

/// Each line of the text becomes a paragraph; blank lines stay blank.
String journalTextToHtml(String text) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return [
    for (final line in lines)
      line.trim().isEmpty
          ? '<p></p>'
          : '<p>${escape.convert(line.replaceAll('\t', '    '))}</p>',
  ].join();
}

const _blocks = {
  'p',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'pre',
  'table',
  'figure',
  'section',
  'article',
  'header',
  'footer',
  'main',
};

/// A Journal page as plain text: one line per paragraph, list items with
/// a bullet or number, table cells separated by tabs.
String journalPlainTextFile(String html) {
  final document = html_parser.parse(html);
  final writer = _PlainText()..walk(document.body ?? document.documentElement!);
  return writer.out
      .toString()
      .split('\n')
      .map((line) => line.trimRight())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// Writes a page's text: one line per paragraph, lists with their bullets
/// or numbers, table cells apart by tabs, and quotations indented.
class _PlainText {
  final out = StringBuffer();

  /// Starts a new line unless one has just started.
  void _line() {
    final text = out.toString();
    if (text.isNotEmpty && !text.endsWith('\n')) out.write('\n');
  }

  void _walkAll(Iterable<dom.Node> nodes, String prefix) {
    for (final node in nodes) {
      walk(node, prefix: prefix);
    }
  }

  void walk(dom.Node node, {String prefix = ''}) {
    if (node is dom.Text) {
      out.write(node.text.replaceAll(RegExp(r'\s+'), ' '));
    } else if (node is! dom.Element) {
      _walkAll(node.nodes, prefix);
    } else if (!_hidden(node)) {
      _element(node, prefix);
    }
  }

  static bool _hidden(dom.Element node) {
    final style = (node.attributes['style'] ?? '').replaceAll(' ', '');
    return const {
          'style',
          'script',
          'head',
          'title',
          'template',
        }.contains(node.localName) ||
        node.attributes.containsKey('hidden') ||
        style.contains('display:none');
  }

  void _element(dom.Element node, String prefix) {
    final tag = node.localName;
    switch (tag) {
      case 'br':
        out.write('\n$prefix');
      case 'hr':
        _line();
        out.write('$prefix———\n');
      case 'span' when node.attributes.containsKey('data-journal-tab'):
        out.write('\t');
      case 'ul' || 'ol':
        _list(node, prefix);
      case 'tr':
        _row(node);
      case 'blockquote':
        _line();
        _walkAll(node.nodes, '$prefix    ');
        _line();
      default:
        final block = _blocks.contains(tag) || tag == 'li';
        if (block) {
          _line();
          out.write(prefix);
        }
        _walkAll(node.nodes, prefix);
        if (block) _line();
    }
  }

  void _list(dom.Element list, String prefix) {
    _line();
    var number = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    for (final item in list.children.where((c) => c.localName == 'li')) {
      out.write(prefix + (list.localName == 'ol' ? '${number++}. ' : '• '));
      _item(item, '$prefix   ');
      _line();
    }
  }

  /// A list item; its first paragraph runs on the marker's line.
  void _item(dom.Element item, String prefix) {
    var first = true;
    for (final child in item.nodes) {
      final paragraph =
          child is dom.Element &&
          (child.localName == 'p' || child.localName == 'div');
      _walkAll(first && paragraph ? child.nodes : [child], prefix);
      if (child is! dom.Text || child.text.trim().isNotEmpty) first = false;
    }
  }

  void _row(dom.Element row) {
    _line();
    final cells = row.children.where(
      (c) => c.localName == 'td' || c.localName == 'th',
    );
    for (final (index, cell) in cells.indexed) {
      if (index > 0) out.write('\t');
      final text = (_PlainText().._walkAll(cell.nodes, '')).out.toString();
      out.write(text.trim().replaceAll('\n', ' '));
    }
    _line();
  }
}

/// Plain text as UTF-8 bytes, with line endings each system expects.
Uint8List journalTextBytes(String html, {bool windowsLineEndings = false}) {
  final text = '${journalPlainTextFile(html)}\n';
  return Uint8List.fromList(
    utf8.encode(windowsLineEndings ? text.replaceAll('\n', '\r\n') : text),
  );
}
