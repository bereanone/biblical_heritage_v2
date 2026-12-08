import 'journal_rtf_layout.dart';
import 'journal_rtf_tables.dart';

/// The character formatting of an RTF group, and what kind of group it is.
/// Each `{` starts a copy; `}` returns to the one before.
class JournalRtfFormat {
  bool bold = false, italic = false, underline = false, strike = false;
  bool superscript = false, subscript = false;
  int? halfPoints;
  int color = 0, highlight = 0;
  int? font;

  /// Text in this group is not shown (font tables, document info and the
  /// like); [destination] names the group when it is one Journal reads.
  bool skip = false;
  String? destination;
  int unicodeSkip = 1;

  JournalRtfFormat copy() => JournalRtfFormat()
    ..bold = bold
    ..italic = italic
    ..underline = underline
    ..strike = strike
    ..superscript = superscript
    ..subscript = subscript
    ..halfPoints = halfPoints
    ..color = color
    ..highlight = highlight
    ..font = font
    ..skip = skip
    ..destination = destination
    ..unicodeSkip = unicodeSkip;

  void plain() {
    bold = italic = underline = strike = superscript = subscript = false;
    halfPoints = null;
    color = highlight = 0;
    font = null;
  }

  /// Makes this group one the reader collects text for, or one it skips
  /// ([name] null).
  void startDestination(String? name) {
    skip = true;
    destination = name;
  }

  /// Reads one character-format word; false when [word] is not one.
  bool read(String word, int? parameter, {required bool hasParameter}) =>
      _toggle(word, !hasParameter || parameter != 0) || _value(word, parameter);

  bool _toggle(String word, bool on) {
    switch (word) {
      case 'b':
        bold = on;
      case 'i':
        italic = on;
      case 'ul' || 'ulnone':
        underline = on && word == 'ul';
      case 'strike' || 'striked':
        strike = on;
      case 'super':
        superscript = on;
        subscript = false;
      case 'sub':
        subscript = on;
        superscript = false;
      case 'nosupersub':
        superscript = subscript = false;
      default:
        return false;
    }
    return true;
  }

  bool _value(String word, int? parameter) {
    switch (word) {
      case 'f':
        font = parameter;
      case 'fs':
        // 12 points is the page's own size.
        halfPoints = parameter == 24 ? null : parameter;
      case 'cf':
        color = parameter ?? 0;
      case 'cb' || 'highlight' || 'chcbpat':
        highlight = parameter ?? 0;
      case 'uc':
        unicodeSkip = parameter ?? 1;
      default:
        return false;
    }
    return true;
  }

  /// The page styles for this formatting.
  List<String> css(
    JournalRtfFontTable fonts,
    int? defaultFont,
    JournalRtfColorTable colors,
  ) {
    final name = font == defaultFont ? null : fonts.fonts[font];
    final size = halfPoints;
    final foreground = colors[color], background = colors[highlight];
    return [
      if (name != null) 'font-family:${journalRtfCssFont(name)}',
      if (size != null) 'font-size:${size / 2}pt',
      if (foreground != null) 'color:$foreground',
      if (background != null) 'background-color:$background',
    ];
  }

  /// The tags this formatting is written with, outermost first.
  List<String> get tags => [
    if (bold) 'strong',
    if (italic) 'em',
    if (underline) 'u',
    if (strike) 's',
    if (superscript) 'sup',
    if (subscript) 'sub',
  ];
}
