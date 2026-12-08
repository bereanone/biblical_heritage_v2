import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'journal_rtf_layout.dart';
import 'journal_rtf_run.dart';

/// Writes a Journal page as Rich Text Format, which Word, Pages, TextEdit
/// and most other writing apps open. It keeps paragraphs, alignment, bold,
/// italic, underline, strikethrough, font sizes, colours, highlights,
/// headings, lists, simple tables, links and embedded PNG or JPEG pictures.
Uint8List journalRtfBytes(String html) =>
    Uint8List.fromList(ascii.encode(journalRtf(html)));

String journalRtf(String html) {
  final document = html_parser.parse(html);
  final writer = _RtfWriter();
  writer.blocks(document.body?.nodes ?? const []);
  return writer.finish();
}

const _pageWidthTwips = 9360; // 6.5 inches of text on Letter paper.

const _headingHalfPoints = {
  'h1': 48,
  'h2': 36,
  'h3': 30,
  'h4': 26,
  'h5': 24,
  'h6': 22,
};

const _blockTags = {
  'p',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'ul',
  'ol',
  'li',
  'blockquote',
  'pre',
  'table',
  'hr',
  'figure',
  'section',
  'article',
  'header',
  'footer',
  'main',
  'tbody',
  'thead',
  'tr',
};

class _RtfWriter {
  final _body = StringBuffer();
  final _colors = <String>[];

  /// Fonts in the order of the RTF font table: Georgia is the page's
  /// font, Courier New is for code, and the rest are the fonts used.
  final _fonts = <String>['Georgia', 'Courier New'];

  int _font(String name) {
    final index = _fonts.indexWhere(
      (font) => font.toLowerCase() == name.toLowerCase(),
    );
    if (index >= 0) return index;
    _fonts.add(name);
    return _fonts.length - 1;
  }

  /// True once something has been written in the current paragraph.
  bool _open = false;

  int _color(String hex) {
    var index = _colors.indexOf(hex);
    if (index < 0) {
      _colors.add(hex);
      index = _colors.length - 1;
    }
    return index + 1;
  }

  String finish() {
    if (_open)
      _body.write(
        r'\par'
        '\n',
      );
    final colors = StringBuffer(r'{\colortbl;');
    for (final hex in _colors) {
      final value = int.parse(hex, radix: 16);
      colors.write(
        '\\red${value >> 16 & 255}\\green${value >> 8 & 255}'
        '\\blue${value & 255};',
      );
    }
    colors.write('}');
    final fonts = StringBuffer(r'{\fonttbl');
    for (var i = 0; i < _fonts.length; i++) {
      final family = switch (i) {
        0 => r'\froman',
        1 => r'\fmodern',
        _ => r'\fnil',
      };
      fonts.write('{\\f$i$family\\fcharset0 ${journalRtfEscape(_fonts[i])};}');
    }
    fonts.write('}');
    return '{\\rtf1\\ansi\\ansicpg1252\\deff0\\uc1\n'
        '$fonts\n'
        '$colors\n'
        '${journalRtfStyleSheet()}\n'
        '\\viewkind4\\f0\\fs24\n'
        '$_body}';
  }

  void _startParagraph(String settings) {
    if (_open)
      _body.write(
        r'\par'
        '\n',
      );
    _body.write(settings);
    _body.write(' ');
    _open = true;
  }

  void _endParagraph() {
    if (!_open) return;
    _body.write(
      r'\par'
      '\n',
    );
    _open = false;
  }

  String _align(dom.Element element) {
    final style = element.attributes['style'] ?? '';
    final value = RegExp(r'text-align\s*:\s*(\w+)').firstMatch(style)?.group(1);
    return switch (value) {
      'center' => r'\qc',
      'right' => r'\qr',
      'justify' => r'\qj',
      _ => r'\ql',
    };
  }

  bool _hidden(dom.Element element) {
    final style = (element.attributes['style'] ?? '').replaceAll(' ', '');
    return element.attributes.containsKey('hidden') ||
        style.contains('display:none') ||
        const {
          'style',
          'script',
          'head',
          'title',
          'template',
        }.contains(element.localName);
  }

  void blocks(
    List<dom.Node> nodes, {
    JournalRtfRun format = const JournalRtfRun(),
    String indent = '',
  }) {
    for (final node in nodes) {
      if (node is dom.Element) {
        if (_hidden(node)) continue;
        if (_blockTags.contains(node.localName)) {
          _block(node, format, indent);
          continue;
        }
      }
      if (!_open) {
        if (node is dom.Text && node.text.trim().isEmpty) continue;
        _startParagraph('\\pard$indent\\ql');
      }
      _inline(node, format);
    }
  }

  void _block(dom.Element element, JournalRtfRun format, String indent) {
    final tag = element.localName!;
    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final level = int.parse(tag.substring(1));
        _startParagraph(
          '\\pard$indent${_align(element)}${journalRtfHeadingCodes(level)}'
          '${journalRtfParagraphCodes(element.attributes['style'] ?? '', spaceBefore: 240, spaceAfter: 120)}',
        );
        _inline(
          element,
          format.copyWith(bold: true, halfPoints: _headingHalfPoints[tag]),
          self: false,
        );
        _endParagraph();
      case 'p':
        _startParagraph(
          '\\pard$indent${_align(element)}'
          '${journalRtfParagraphCodes(element.attributes['style'] ?? '', spaceAfter: 120)}',
        );
        _inline(element, format, self: false);
        _endParagraph();
      case 'pre':
        _startParagraph('\\pard$indent\\ql');
        _inline(element, format.copyWith(monospace: true), self: false);
        _endParagraph();
      case 'hr':
        _endParagraph();
        _body.write(
          r'\pard\brdrb\brdrs\brdrw10\brsp20 \par'
          '\n',
        );
      case 'blockquote':
        _endParagraph();
        blocks(element.nodes, format: format, indent: '$indent\\li720');
        _endParagraph();
      case 'ul' || 'ol':
        _list(element, format, indent);
      case 'table':
        _endParagraph();
        _table(element, format);
      default:
        _endParagraph();
        blocks(element.nodes, format: format, indent: indent);
        _endParagraph();
    }
  }

  void _list(dom.Element element, JournalRtfRun format, String indent) {
    _endParagraph();
    var number = int.tryParse(element.attributes['start'] ?? '') ?? 1;
    final depth = RegExp(r'\\li').allMatches(indent).length;
    final left = 360 * (depth + 2);
    for (final item in element.children) {
      if (item.localName != 'li' || _hidden(item)) continue;
      final marker = element.localName == 'ol' ? '${number++}.' : '\\u8226?';
      _startParagraph('\\pard\\li$left\\fi-360\\tx$left\\sa60');
      _body.write('$marker\\tab ');
      _listItem(item, format, '\\li$left');
      _endParagraph();
    }
  }

  /// A list item's text runs on its marker's line; nested lists and later
  /// paragraphs follow, indented under it.
  void _listItem(dom.Element item, JournalRtfRun format, String indent) {
    var first = true;
    for (final node in item.nodes) {
      final block = node is dom.Element && _blockTags.contains(node.localName);
      if (block &&
          (node.localName == 'p' || node.localName == 'div') &&
          first) {
        _inline(node, format, self: false);
        first = false;
      } else if (block) {
        _endParagraph();
        blocks([node], format: format, indent: indent);
      } else {
        if (!_open) _startParagraph('\\pard$indent\\ql');
        _inline(node, format);
        if (node is! dom.Text || node.text.trim().isNotEmpty) first = false;
      }
    }
  }

  void _table(dom.Element table, JournalRtfRun format) {
    final rows = table
        .querySelectorAll('tr')
        .where((row) => row.children.isNotEmpty)
        .toList();
    if (rows.isEmpty) return;
    final columns = rows
        .map((row) => row.children.length)
        .reduce((a, b) => a > b ? a : b);
    final width = _pageWidthTwips ~/ columns;
    for (final row in rows) {
      _body.write(r'\trowd\trgaph108\trleft0');
      for (var i = 1; i <= columns; i++) {
        _body.write(
          r'\clbrdrt\brdrs\brdrw10\clbrdrl\brdrs\brdrw10'
          r'\clbrdrb\brdrs\brdrw10\clbrdrr\brdrs\brdrw10'
          '\\cellx${width * i}',
        );
      }
      _body.write('\n');
      for (var i = 0; i < columns; i++) {
        _body.write(r'\pard\intbl ');
        _open = false;
        if (i < row.children.length) _cell(row.children[i], format);
        _body.write(
          r'\cell'
          '\n',
        );
      }
      _body.write(
        r'\row'
        '\n',
      );
    }
    _body.write(
      r'\pard'
      '\n',
    );
    _open = false;
  }

  /// A table cell's paragraphs, kept apart by \par inside the cell.
  void _cell(dom.Element cell, JournalRtfRun format) {
    final cellFormat = cell.localName == 'th'
        ? format.copyWith(bold: true)
        : format;
    var firstParagraph = true;
    for (final node in cell.nodes) {
      final block =
          node is dom.Element &&
          _blockTags.contains(node.localName) &&
          node.localName != 'table';
      if (block && !firstParagraph) _body.write(r'\par ');
      _inline(node, cellFormat, self: !block);
      if (block || node is! dom.Text || node.text.trim().isNotEmpty) {
        firstParagraph = false;
      }
    }
  }

  String _codes(JournalRtfRun format) {
    final codes = StringBuffer();
    if (format.bold) codes.write(r'\b');
    if (format.italic) codes.write(r'\i');
    if (format.underline) codes.write(r'\ul');
    if (format.strike) codes.write(r'\strike');
    if (format.superscript) codes.write(r'\super');
    if (format.subscript) codes.write(r'\sub');
    if (format.monospace) codes.write(r'\f1');
    if (format.font case final font? when !format.monospace) {
      final index = _font(font);
      if (index != 0) codes.write('\\f$index');
    }
    if (format.halfPoints case final size?) codes.write('\\fs$size');
    if (format.color case final hex?) codes.write('\\cf${_color(hex)}');
    if (format.highlight case final hex?) {
      final index = _color(hex);
      codes.write('\\cb$index\\chcbpat$index');
    }
    return codes.toString();
  }

  /// Writes [node]'s text. When [self] is false, [node]'s own tag (a
  /// paragraph or heading) has already been handled and only its formatting
  /// styles apply.
  void _inline(dom.Node node, JournalRtfRun format, {bool self = true}) {
    if (node is dom.Text) {
      final text = node.text.replaceAll(RegExp(r'[\r\n\t ]+'), ' ');
      if (text.isEmpty) return;
      final codes = _codes(format);
      _body.write(
        codes.isEmpty
            ? journalRtfEscape(text)
            : '{$codes ${journalRtfEscape(text)}}',
      );
      return;
    }
    if (node is! dom.Element || _hidden(node)) return;
    if (_special(node, self: self)) return;
    final next = format.styledBy(node);
    final href = self && node.localName == 'a' ? node.attributes['href'] : null;
    if (href != null && href.isNotEmpty) return _link(node, next, href);
    for (final child in node.nodes) {
      if (child is dom.Element && _blockTags.contains(child.localName)) {
        // A block inside a paragraph, such as a list in a table cell.
        _body.write(r'\line ');
        _inline(child, next, self: false);
      } else {
        _inline(child, next);
      }
    }
  }

  /// Line breaks, pictures and tabs; false for any other element.
  bool _special(dom.Element node, {required bool self}) {
    final tag = node.localName;
    if (self && tag == 'br') {
      _body.write(r'\line ');
    } else if (self && tag == 'img') {
      _body.write(journalRtfPicture(node));
    } else if (tag == 'span' &&
        node.attributes.containsKey('data-journal-tab')) {
      _body.write(r'\tab ');
    } else {
      return false;
    }
    return true;
  }

  void _link(dom.Element node, JournalRtfRun format, String href) {
    _body.write(
      '{\\field{\\*\\fldinst{HYPERLINK "${journalRtfEscape(href).replaceAll('"', '')}"}}'
      '{\\fldrslt ',
    );
    for (final child in node.nodes) {
      _inline(child, format.copyWith(underline: true, color: '1155CC'));
    }
    _body.write('}}');
  }
}
