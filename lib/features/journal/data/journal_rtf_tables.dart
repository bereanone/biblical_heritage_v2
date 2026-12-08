import 'dart:convert';
import 'dart:typed_data';

/// The tables at the top of an RTF file that the Journal's RTF reader
/// collects before it reads the text: fonts, colours, the style sheet's
/// headings, and the data of each picture.

/// The font table: font numbers and their names.
class JournalRtfFontTable {
  final fonts = <int, String>{};
  int? _number;
  final _name = StringBuffer();

  void control(String word, int? parameter) {
    if (word != 'f') return;
    _number = parameter;
    _name.clear();
  }

  void text(String text) {
    for (final char in text.split('')) {
      if (char != ';') {
        _name.write(char);
        continue;
      }
      final name = _name.toString().trim();
      if (_number case final number? when name.isNotEmpty) {
        fonts[number] = name;
      }
      _name.clear();
    }
  }
}

/// The colour table: colour numbers and their CSS colours. Colour 0, and
/// any entry without a colour, is the text's own colour (null).
class JournalRtfColorTable {
  final colors = <String?>[];
  final _parts = <String, int>{};

  void control(String word, int? parameter) {
    if (const {'red', 'green', 'blue'}.contains(word)) {
      _parts[word] = parameter ?? 0;
    }
  }

  void text(String text) {
    for (final _ in ';'.allMatches(text)) {
      colors.add(
        _parts.isEmpty
            ? null
            : '#${[
                for (final part in const ['red', 'green', 'blue']) _hex(_parts[part] ?? 0),
              ].join()}',
      );
      _parts.clear();
    }
  }

  static String _hex(int value) =>
      value.clamp(0, 255).toRadixString(16).padLeft(2, '0');

  /// The colour numbered [index], when it is one.
  String? operator [](int index) =>
      index > 0 && index < colors.length ? colors[index] : null;
}

/// The style sheet: which style numbers are headings, and of which level.
class JournalRtfStyleSheet {
  final headings = <int, int>{};
  int _style = 0;
  int? _outline;
  final _name = StringBuffer();

  void reset() {
    _style = 0;
    _outline = null;
    _name.clear();
  }

  void control(String word, int? parameter) {
    if (word == 's') _style = parameter ?? 0;
    if (word == 'outlinelevel') _outline = parameter;
  }

  void text(String text) {
    for (final char in text.split('')) {
      if (char != ';') {
        _name.write(char);
        continue;
      }
      final level = _level();
      if (level != null) headings[_style] = level;
      reset();
    }
  }

  int? _level() {
    final outline = _outline;
    if (outline != null && outline >= 0 && outline <= 5) return outline + 1;
    final named = RegExp(
      r'^heading\s*([1-6])$',
      caseSensitive: false,
    ).firstMatch(_name.toString().trim());
    return int.tryParse(named?.group(1) ?? '');
  }
}

/// A picture's data: PNG or JPEG bytes written as hex digits, and its size.
class JournalRtfPicture {
  final _hex = StringBuffer();
  String? _kind;
  int? _width, _height;

  void start() {
    _hex.clear();
    _kind = null;
    _width = _height = null;
  }

  void control(String word, int? parameter) {
    switch (word) {
      case 'pngblip' || 'jpegblip':
        _kind = word.replaceFirst('blip', '');
      case 'picwgoal':
        _width = parameter;
      case 'pichgoal':
        _height = parameter;
      case 'picscalex':
        _width = _scaled(_width, parameter);
      case 'picscaley':
        _height = _scaled(_height, parameter);
    }
  }

  static int? _scaled(int? size, int? percent) =>
      size == null || percent == null ? size : size * percent ~/ 100;

  void text(String text) => _hex.write(text);

  /// The picture as an `<img>`, or null when it is not a PNG or JPEG.
  String? html() {
    final kind = _kind;
    final hex = _hex.toString().replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (kind == null || hex.length < 16) return null;
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    final width = _width, height = _height;
    // Sizes are in twips: 15 to a pixel.
    final size = width != null && height != null
        ? ' width="${(width / 15).round()}" height="${(height / 15).round()}"'
        : '';
    return '<img src="data:image/$kind;base64,${base64Encode(bytes)}"$size>';
  }
}

/// A table's rows, collected cell by cell as the text is read.
class JournalRtfTable {
  final _cells = <String>[];
  final _paragraphs = <String>[];
  final _rows = <List<String>>[];

  /// Whether rows are waiting and no row is part way through.
  bool get finishedRows => _rows.isNotEmpty && _cells.isEmpty;

  void addParagraph(String html) => _paragraphs.add(html);

  void endCell() {
    _cells.add(
      _paragraphs.map((p) => p.trim().isEmpty ? '<p></p>' : '<p>$p</p>').join(),
    );
    _paragraphs.clear();
  }

  void endRow() {
    if (_cells.isNotEmpty) _rows.add(List.of(_cells));
    _cells.clear();
  }

  /// The table as page HTML, emptied for the next; '' when there is none.
  String take() {
    if (_rows.isEmpty) return '';
    final out = StringBuffer('<table><tbody>');
    for (final row in _rows) {
      out.write('<tr>');
      for (final cell in row) {
        out.write('<td>${cell.isEmpty ? '<p></p>' : cell}</td>');
      }
      out.write('</tr>');
    }
    out.write('</tbody></table>');
    _rows.clear();
    return out.toString();
  }
}

/// A list, gathered from paragraphs that start with a bullet or number
/// and a tab.
class JournalRtfList {
  String? _tag;
  final _items = <String>[];

  static final _bullet = RegExp(r'^\s*[•◦▪·‣\-–]\s*\t');
  static final _number = RegExp(r'^\s*\d+[.)]?\s*\t');

  /// Adds [html] as an item when it starts with a marker; returns the list
  /// it ends, if it starts a different kind, or null when it is no item.
  String? add(String html) {
    final plain = html.replaceAll(RegExp(r'<[^>]*>'), '');
    final tag = _bullet.hasMatch(plain)
        ? 'ul'
        : _number.hasMatch(plain)
        ? 'ol'
        : null;
    if (tag == null) return null;
    final ended = _tag == tag ? '' : take();
    _tag = tag;
    _items.add(_withoutMarker(html));
    return ended;
  }

  /// Removes the bullet or number and the tab after it from an item.
  static String _withoutMarker(String html) => html
      .replaceFirstMapped(
        RegExp(r'^((?:<[^>]*>)*)\s*(?:[•◦▪·‣\-–]|\d+[.)]?)\s*((?:<[^>]*>)*)\t'),
        (match) => '${match.group(1)}${match.group(2)}',
      )
      .replaceAll(RegExp(r'<(\w+)[^>]*></\1>'), '');

  /// The list as page HTML, emptied for the next; '' when there is none.
  String take() {
    final tag = _tag;
    if (tag == null) return '';
    final html =
        '<$tag>${_items.map((item) => '<li><p>$item</p></li>').join()}</$tag>';
    _tag = null;
    _items.clear();
    return html;
  }
}
