/// Paragraph layout and fonts shared by the Journal's RTF reader and
/// writer: indents, space before and after, line spacing, headings, and
/// font names.
///
/// The writing page stores indents in pixels (`margin-left`,
/// `margin-right`, `text-indent`), space before and after in points
/// (`margin-top`, `margin-bottom`) and line spacing as a multiple of the
/// line (`line-height: 1.5`). RTF measures in twips: 1/20 of a point,
/// or 1/15 of a pixel.
library;

const _twipsPerPixel = 15;
const _twipsPerPoint = 20;

/// The heading names Word and Pages use, matched to RTF's outline levels.
String journalRtfHeadingName(int level) => 'heading $level';

/// The style sheet the writer puts at the top of a file, so Word and Pages
/// see headings as headings (and can build a table of contents from them).
String journalRtfStyleSheet() {
  final out = StringBuffer(r'{\stylesheet{\s0\snext0 Normal;}');
  for (var level = 1; level <= 6; level++) {
    out.write(
      '{\\s$level\\outlinelevel${level - 1}\\sbasedon0\\snext0 '
      '${journalRtfHeadingName(level)};}',
    );
  }
  out.write('}');
  return out.toString();
}

/// RTF codes for a heading of [level] (1 to 6).
String journalRtfHeadingCodes(int level) =>
    '\\s$level\\outlinelevel${level - 1}';

Map<String, String> _styles(String style) => {
  for (final rule in style.split(';'))
    if (rule.indexOf(':') case final colon when colon > 0)
      rule.substring(0, colon).trim().toLowerCase(): rule
          .substring(colon + 1)
          .trim()
          .toLowerCase(),
};

double? _pixels(String? value) {
  if (value == null) return null;
  final match = RegExp(
    r'^(-?[\d.]+)\s*(px|pt|in|cm|mm|em)?$',
  ).firstMatch(value);
  if (match == null) return null;
  final number = double.tryParse(match.group(1)!);
  if (number == null) return null;
  return number *
      switch (match.group(2)) {
        'pt' => 4 / 3,
        'in' => 96,
        'cm' => 96 / 2.54,
        'mm' => 96 / 25.4,
        'em' => 16,
        _ => 1,
      };
}

double? _points(String? value) {
  final pixels = _pixels(value);
  return pixels == null ? null : pixels * 0.75;
}

/// RTF paragraph codes for a paragraph's `style` attribute. [spaceBefore]
/// and [spaceAfter] are used when the paragraph sets none of its own.
String journalRtfParagraphCodes(
  String style, {
  int spaceBefore = 0,
  int spaceAfter = 0,
}) {
  final rules = _styles(style);
  final codes = StringBuffer();
  void twips(String code, double? value) {
    if (value != null && value != 0) codes.write('\\$code${value.round()}');
  }

  twips('li', (_pixels(rules['margin-left']) ?? 0) * _twipsPerPixel);
  twips('ri', (_pixels(rules['margin-right']) ?? 0) * _twipsPerPixel);
  twips('fi', (_pixels(rules['text-indent']) ?? 0) * _twipsPerPixel);
  final before = _points(rules['margin-top']);
  final after = _points(rules['margin-bottom']);
  final sb = before == null ? spaceBefore : (before * _twipsPerPoint).round();
  final sa = after == null ? spaceAfter : (after * _twipsPerPoint).round();
  if (sb > 0) codes.write('\\sb$sb');
  if (sa > 0) codes.write('\\sa$sa');
  final lines = double.tryParse(rules['line-height'] ?? '');
  if (lines != null && lines >= 0.5 && lines <= 5) {
    codes.write('\\sl${(lines * 240).round()}\\slmult1');
  }
  return codes.toString();
}

/// A paragraph's layout as RTF describes it, read back into page styles.
class JournalRtfParagraph {
  int left = 0, right = 0, first = 0, before = 0, after = 0;
  int line = 0;
  bool lineMultiple = false;
  int? outline;
  int style = 0;

  void reset() {
    left = right = first = before = after = line = 0;
    lineMultiple = false;
    outline = null;
    style = 0;
  }

  /// Reads one paragraph code; false when [word] is not one of them.
  bool read(String word, int? value) {
    final set = _setters[word];
    set?.call(this, value);
    return set != null;
  }

  static final _setters = <String, void Function(JournalRtfParagraph, int?)>{
    'li': (p, v) => p.left = v ?? 0,
    'ri': (p, v) => p.right = v ?? 0,
    'fi': (p, v) => p.first = v ?? 0,
    'sb': (p, v) => p.before = v ?? 0,
    'sa': (p, v) => p.after = v ?? 0,
    'sl': (p, v) => p.line = v ?? 0,
    'slmult': (p, v) => p.lineMultiple = v == 1,
    'outlinelevel': (p, v) => p.outline = v,
    's': (p, v) => p.style = v ?? 0,
  };

  /// The heading level (1 to 6), from the outline level or the style.
  int? headingLevel(Map<int, int> headingStyles) {
    if (outline case final level? when level >= 0 && level <= 5) {
      return level + 1;
    }
    return headingStyles[style];
  }

  /// The page styles for this paragraph. Spacing the Journal's own RTF
  /// writes by default ([defaultBefore], [defaultAfter]) is left out, so a
  /// round trip does not add spacing to every paragraph.
  List<String> css({int defaultBefore = 0, int defaultAfter = 0}) {
    String number(double value) => value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    return [
      if (left > 0) 'margin-left:${number(left / _twipsPerPixel)}px',
      if (right > 0) 'margin-right:${number(right / _twipsPerPixel)}px',
      if (first != 0) 'text-indent:${number(first / _twipsPerPixel)}px',
      if (before > 0 && before != defaultBefore)
        'margin-top:${number(before / _twipsPerPoint)}pt',
      if (after > 0 && after != defaultAfter)
        'margin-bottom:${number(after / _twipsPerPoint)}pt',
      if (_lines() case final lines?) 'line-height:${number(lines)}',
    ];
  }

  double? _lines() {
    if (line == 0) return null;
    // A multiple of single spacing, or an exact height in twips, taken
    // against 12-point text.
    final lines = lineMultiple
        ? line / 240
        : line.abs() / _twipsPerPoint / 14.4;
    if (lineMultiple && line == 240) return null;
    final rounded = (lines * 100).round() / 100;
    return rounded < 0.5 || rounded > 5 ? null : rounded;
  }
}

/// The first font in a CSS `font-family` list, with generic names given
/// the font Word and Pages would show.
String? journalRtfFontName(String family) {
  final first = family
      .split(',')
      .first
      .trim()
      .replaceAll(RegExp(r'''["']'''), '');
  if (first.isEmpty) return null;
  return switch (first.toLowerCase()) {
    'serif' || 'ui-serif' => 'Times New Roman',
    'sans-serif' ||
    'system-ui' ||
    'ui-sans-serif' ||
    '-apple-system' => 'Helvetica',
    'monospace' || 'ui-monospace' => 'Courier New',
    'cursive' || 'fantasy' || 'inherit' || 'initial' => null,
    _ => first,
  };
}

/// A font name from an RTF font table, safe to use in a page style.
String journalRtfCssFont(String name) {
  // TextEdit names a font's style too, as in "Helvetica-Bold"; the bold or
  // italic is already marked on the text, so only the family is kept.
  final clean = name
      .replaceAll(RegExp(r'''["'<>;{}\\]'''), '')
      .replaceFirst(
        RegExp(
          r'-(?:Bold|Italic|Oblique|BoldItalic|BoldOblique|Regular|Roman|'
          r'Light|Medium|Semibold|SemiBold)$',
        ),
        '',
      )
      .trim();
  final family = _familyFromPostScript(clean);
  return family.contains(' ') ? "'$family'" : family;
}

/// Turns a PostScript font name, as TextEdit writes ("TimesNewRomanPSMT",
/// "ArialMT"), into its family name ("Times New Roman", "Arial").
String _familyFromPostScript(String name) {
  if (name.contains(' ')) return name;
  final match = RegExp(r'^(.+?)(?:PSMT|PS|MT)$').firstMatch(name);
  if (match == null) return name;
  return match
      .group(1)!
      .replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'),
        (m) => '${m.group(1)} ${m.group(2)}',
      );
}

/// Groups whose text is never part of the page.
const journalRtfIgnoredGroups = {
  'info',
  'header',
  'footer',
  'headerl',
  'headerr',
  'headerf',
  'footerl',
  'footerr',
  'footerf',
  'footnote',
  'listtable',
  'listoverridetable',
  'rsidtbl',
  'generator',
  'xmlnstbl',
  'themedata',
  'colorschememapping',
  'latentstyles',
  'datastore',
  'filetbl',
  'revtbl',
  'pgdsctbl',
  'nonshppict',
  'object',
  'expandedcolortbl',
  'operator',
  'author',
  'title',
  'subject',
  'keywords',
  'comment',
  'doccomm',
  'company',
  'mmathPr',
  'pntxta',
  'pntxtb',
};

/// Windows-1252 characters 0x80–0x9F, which Latin-1 lacks.
const journalRtfCp1252 = [
  0x20AC,
  0x81,
  0x201A,
  0x0192,
  0x201E,
  0x2026,
  0x2020,
  0x2021,
  0x02C6,
  0x2030,
  0x0160,
  0x2039,
  0x0152,
  0x8D,
  0x017D,
  0x8F,
  0x90,
  0x2018,
  0x2019,
  0x201C,
  0x201D,
  0x2022,
  0x2013,
  0x2014,
  0x02DC,
  0x2122,
  0x0161,
  0x203A,
  0x0153,
  0x9D,
  0x017E,
  0x0178,
];
