import 'dart:convert';
import 'dart:typed_data';

import 'journal_document_file.dart';
import 'journal_rtf_format.dart';
import 'journal_rtf_layout.dart';
import 'journal_rtf_tables.dart';

/// Reads a Rich Text Format file (from Word, Pages, TextEdit and others)
/// into a Journal page. Paragraphs, alignment, bold, italic, underline,
/// strikethrough, font sizes, colours, highlights, lists, tables, links and
/// PNG or JPEG pictures come through; layout RTF cannot describe simply,
/// such as columns or text boxes, comes through as ordinary paragraphs.
class JournalRtfFile {
  static const maxBytes = 20 * 1024 * 1024;

  static JournalDocumentFile decode(
    Uint8List bytes, {
    required String filenameTitle,
  }) {
    if (bytes.length > maxBytes) {
      throw const FormatException('This RTF document is too large to open.');
    }
    final source = latin1.decode(bytes, allowInvalid: true);
    if (!source.trimLeft().startsWith(r'{\rtf')) {
      throw const FormatException('This is not an RTF document.');
    }
    final html = journalRtfToHtml(source);
    if (html.replaceAll(RegExp(r'<[^>]*>'), '').trim().isEmpty &&
        !html.contains('<img')) {
      throw const FormatException('This RTF document has no content.');
    }
    if (utf8.encode(html).length > JournalDocumentFile.maxBytes) {
      throw const FormatException(
        'This RTF document has too much content for one Journal document.',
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

/// Plain characters RTF writes as control words.
const _symbols = {
  'line': '\n',
  'tab': '\t',
  'emdash': '—',
  'endash': '–',
  'bullet': '•',
  'lquote': '‘',
  'rquote': '’',
  'ldblquote': '“',
  'rdblquote': '”',
};

const _alignments = {
  'ql': 'left',
  'qc': 'center',
  'qr': 'right',
  'qj': 'justify',
};

/// Groups whose text the reader collects instead of showing.
const _destinations = {'fonttbl', 'stylesheet', 'colortbl', 'pict', 'fldinst'};

class _Reader {
  _Reader(this.source);

  final String source;
  int _at = 0;
  var _state = JournalRtfFormat();
  final _stack = <JournalRtfFormat>[];

  final _out = StringBuffer();
  final _paragraph = StringBuffer();
  String _align = 'left';
  final _layout = JournalRtfParagraph();

  final _fonts = JournalRtfFontTable();
  final _colors = JournalRtfColorTable();
  final _sheet = JournalRtfStyleSheet();
  final _picture = JournalRtfPicture();
  int? _defaultFont;

  // Tables: cells of the row being read, and the rows so far.
  bool _inTable = false;
  final _table = JournalRtfTable();

  // Links.
  final _fieldInstruction = StringBuffer();
  String? _linkTarget;
  int? _resultDepth;

  final _list = JournalRtfList();

  /// Text written with the current formatting, waiting to be closed.
  String _openSpan = '';
  String _spanText = '';

  String _styleKey() =>
      '${_state.css(_fonts, _defaultFont, _colors).join(';')}|'
      '${_state.tags.join(',')}';

  void _flushSpan() {
    if (_spanText.isEmpty) return;
    final [style, tagList] = _openSpan.split('|');
    final tags = tagList.isEmpty ? <String>[] : tagList.split(',');
    var text = const HtmlEscape(HtmlEscapeMode.element).convert(_spanText);
    for (final tag in tags.reversed) {
      text = '<$tag>$text</$tag>';
    }
    if (style.isNotEmpty) text = '<span style="$style">$text</span>';
    if (_linkTarget case final target?) {
      final href = const HtmlEscape(HtmlEscapeMode.attribute).convert(target);
      text = '<a href="$href">$text</a>';
    }
    _paragraph.write(text);
    _spanText = '';
  }

  /// A table ends when text arrives in a paragraph not marked as in it.
  void _checkTableEnd() {
    if (!_inTable && _table.finishedRows) _flushTable();
  }

  void _text(String text) {
    if (_state.skip) {
      if (_state.destination == 'fldinst') _fieldInstruction.write(text);
      return;
    }
    _checkTableEnd();
    final key = '${_styleKey()}${_linkTarget ?? ''}';
    if (key != _openSpan && _spanText.isNotEmpty) _flushSpan();
    _openSpan = key.substring(0, key.length - (_linkTarget ?? '').length);
    _spanText += text;
  }

  void _endParagraph() {
    _checkTableEnd();
    _flushSpan();
    final content = _paragraph.toString();
    _paragraph.clear();
    if (_inTable) {
      _table.addParagraph(content);
      return;
    }
    if (_list.add(content) case final ended?) {
      _out.write(ended);
      return;
    }
    _flushList();
    final level = _layout.headingLevel(_sheet.headings);
    final rules = [
      if (_align != 'left') 'text-align:$_align',
      ..._layout.css(defaultBefore: level == null ? 0 : 240, defaultAfter: 120),
    ];
    final style = rules.isEmpty ? '' : ' style="${rules.join(';')}"';
    if (level != null && content.trim().isNotEmpty) {
      // A heading's size and weight come from being a heading.
      final text = content
          .replaceAll(RegExp(r'</?strong>'), '')
          .replaceAll(RegExp(r'font-size:[\d.]+pt;?'), '')
          .replaceAllMapped(
            RegExp(r'<span style=""\s*>(.*?)</span>'),
            (match) => match.group(1)!,
          );
      _out.write('<h$level$style>${_unwrapEmptySpans(text)}</h$level>');
      return;
    }
    _out.write(content.trim().isEmpty ? '<p></p>' : '<p$style>$content</p>');
  }

  String _unwrapEmptySpans(String html) {
    var out = html;
    for (var previous = ''; previous != out;) {
      previous = out;
      out = out.replaceAllMapped(
        RegExp(r'<span style="">((?:(?!<span)[\s\S])*?)</span>'),
        (match) => match.group(1)!,
      );
    }
    return out;
  }

  void _flushList() => _out.write(_list.take());

  void _endCell() {
    if (_paragraph.isNotEmpty || _spanText.isNotEmpty) _endParagraph();
    _table.endCell();
  }

  void _flushTable() {
    final table = _table.take();
    if (table.isEmpty) return;
    _flushList();
    _out.write(table);
  }

  void _control(String word, int? parameter, bool hasParameter) {
    if (_tableControl(word, parameter)) return;
    if (_symbols[word] case final symbol?) return _text(symbol);
    if (_alignments[word] case final align?) {
      _align = align;
      return;
    }
    if (_state.read(word, parameter, hasParameter: hasParameter) ||
        _layout.read(word, parameter) ||
        _structure(word, parameter)) {
      return;
    }
    _startDestination(word);
  }

  /// A word inside one of the tables at the top of the file.
  bool _tableControl(String word, int? parameter) {
    switch (_state.destination) {
      case 'fonttbl':
        _fonts.control(word, parameter);
      case 'stylesheet':
        _sheet.control(word, parameter);
      case 'colortbl':
        _colors.control(word, parameter);
      case 'pict':
        _picture.control(word, parameter);
      default:
        return false;
    }
    return true;
  }

  /// Paragraphs, table cells, Unicode characters and links.
  bool _structure(String word, int? parameter) {
    switch (word) {
      case 'par' || 'sect':
        if (!_state.skip) _endParagraph();
      case 'pard':
        _align = 'left';
        _layout.reset();
        if (!_state.skip) _inTable = false;
      case 'intbl':
        _inTable = true;
      case 'cell' || 'nestcell':
        _endCell();
      case 'row' || 'nestrow':
        _table.endRow();
      case 'plain':
        _state.plain();
      case 'deff':
        _defaultFont = parameter;
      case 'u':
        _unicode(parameter);
      case 'field':
        _fieldInstruction.clear();
      case 'fldrslt':
        _startLink();
      default:
        return false;
    }
    return true;
  }

  void _startDestination(String word) {
    if (_destinations.contains(word)) {
      _state.startDestination(word);
      if (word == 'stylesheet') _sheet.reset();
      if (word == 'pict') _picture.start();
    } else if (journalRtfIgnoredGroups.contains(word)) {
      _state.startDestination(null);
    }
  }

  void _unicode(int? parameter) {
    if (parameter == null) return;
    _text(String.fromCharCode(parameter < 0 ? parameter + 65536 : parameter));
    _skipFallback(_state.unicodeSkip);
  }

  void _startLink() {
    final target = RegExp(
      r'HYPERLINK\s+"([^"]+)"',
    ).firstMatch(_fieldInstruction.toString())?.group(1);
    if (target == null || !_safeLink(target)) return;
    _flushSpan();
    _linkTarget = target;
    _resultDepth = _stack.length;
  }

  bool _safeLink(String target) {
    final uri = Uri.tryParse(target);
    return uri != null &&
        const {'http', 'https', 'mailto', 'studybible'}.contains(uri.scheme);
  }

  /// Skips the plain-text stand-in that follows a \u character.
  void _skipFallback(int count) {
    for (var skipped = 0; skipped < count && _at < source.length;) {
      final char = source[_at];
      if (char == '\\' && _at + 1 < source.length && source[_at + 1] == "'") {
        _at += 4;
      } else if (char == '{' || char == '}' || char == '\\') {
        return;
      } else if (char != '\r' && char != '\n') {
        _at++;
      } else {
        _at++;
        continue;
      }
      skipped++;
    }
  }

  void _openGroup() {
    _stack.add(_state);
    _state = _state.copy();
    if (_state.destination == 'stylesheet') _sheet.reset();
    // "{\*\word" marks a group that may be skipped if not understood.
    if (source.startsWith(r'\*', _at)) {
      _at += 2;
      final word = RegExp(r'\\([a-zA-Z]+)').matchAsPrefix(source, _at);
      if (word?.group(1) != 'fldinst') _state.startDestination(null);
    }
  }

  void _closeGroup() {
    if (_state.destination == 'pict' &&
        (_stack.isEmpty || _stack.last.destination != 'pict')) {
      if (_picture.html() case final image?) {
        _flushSpan();
        _paragraph.write(image);
      }
    }
    if (_stack.isEmpty) return;
    _state = _stack.removeLast();
    if (_resultDepth != null && _stack.length < _resultDepth!) {
      _flushSpan();
      _linkTarget = null;
      _resultDepth = null;
    }
  }

  String read() {
    while (_at < source.length) {
      _step();
    }
    if (_paragraph.isNotEmpty || _spanText.isNotEmpty) _endParagraph();
    _flushTable();
    _flushList();
    return _out.toString();
  }

  void _step() {
    switch (source[_at]) {
      case '{':
        _at++;
        _openGroup();
      case '}':
        _at++;
        _closeGroup();
      case '\\':
        _escape();
      case '\r' || '\n':
        _at++;
      default:
        final end = source.indexOf(RegExp(r'[\\{}\r\n]'), _at);
        final text = source.substring(_at, end < 0 ? source.length : end);
        _at += text.length;
        _groupText(text);
    }
  }

  void _groupText(String text) {
    switch (_state.destination) {
      case 'colortbl':
        _colors.text(text);
      case 'fonttbl':
        _fonts.text(text);
      case 'stylesheet':
        _sheet.text(text);
      case 'pict':
        _picture.text(text);
      default:
        _text(text);
    }
  }

  void _escape() {
    final next = _at + 1 < source.length ? source[_at + 1] : '';
    if (next == "'") return _hexCharacter();
    if (_escapedSymbol(next)) return;
    final match = RegExp(
      r'\\([a-zA-Z]{1,32})(-?\d{1,10})? ?',
    ).matchAsPrefix(source, _at);
    if (match == null) {
      _at += 2;
      return;
    }
    _at = match.end;
    final number = match.group(2);
    _control(
      match.group(1)!,
      number == null ? null : int.tryParse(number),
      number != null,
    );
  }

  /// \'hh: a character from the Windows code page.
  void _hexCharacter() {
    final value = int.tryParse(
      source.substring(_at + 2, (_at + 4).clamp(0, source.length)),
      radix: 16,
    );
    _at += 4;
    if (value == null) return;
    _text(
      String.fromCharCode(
        value >= 0x80 && value < 0xA0 ? journalRtfCp1252[value - 0x80] : value,
      ),
    );
  }

  /// A backslash before a symbol or a line break; false for a control word.
  bool _escapedSymbol(String next) {
    switch (next) {
      case '\r' || '\n':
        // TextEdit ends paragraphs with a backslash before the line break.
        if (!_state.skip) _endParagraph();
      case '~':
        _text('\u00A0');
      case '_':
        _text('-');
      case '-':
        break; // An optional hyphen.
      case '\\' || '{' || '}':
        if (_state.destination == 'fldinst') {
          _fieldInstruction.write(next);
        } else {
          _text(next);
        }
      default:
        return false;
    }
    _at += 2;
    return true;
  }
}

/// Converts RTF source to Journal page HTML.
String journalRtfToHtml(String source) => _Reader(source).read();
