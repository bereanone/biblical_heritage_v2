enum JournalPaper {
  letter('Letter', 612, 792),
  a4('A4', 595.3, 841.9),
  legal('Legal', 612, 1008);

  const JournalPaper(this.label, this.width, this.height);
  final String label;
  final double width, height;
}

enum JournalMargins {
  automatic('Automatic', null),
  narrow('Narrow (½ in)', 36),
  normal('Normal (1 in)', 72),
  wide('Wide (1½ in)', 108);

  const JournalMargins(this.label, this.points);
  final String label;
  final double? points;
}

enum JournalPageNumbers {
  none('None'),
  header('Header'),
  footer('Footer'),
  both('Header and footer');

  const JournalPageNumbers(this.label);
  final String label;
  bool get inHeader => this == header || this == both;
  bool get inFooter => this == footer || this == both;
}

typedef JournalPageEdges = ({
  double left,
  double right,
  double top,
  double bottom,
});

typedef JournalPageFieldStyle = ({
  String fontFamily,
  double? fontSize,
  String color,
  String align,
  bool bold,
  bool italic,
  bool underline,
});

const emptyPageFieldStyle = (
  fontFamily: '',
  fontSize: null as double?,
  color: '',
  align: '',
  bold: false,
  italic: false,
  underline: false,
);

JournalPageFieldStyle _readPageFieldStyle(Object? raw) {
  if (raw is! Map) return emptyPageFieldStyle;
  final fontFamily = raw['fontFamily'];
  final fontSize = raw['fontSize'];
  final color = raw['color'];
  final align = raw['align'];
  return (
    fontFamily:
        fontFamily is String &&
            RegExp(r"""^[a-zA-Z0-9 ,'"-]{1,80}$""").hasMatch(fontFamily)
        ? fontFamily
        : '',
    fontSize:
        fontSize is num && fontSize.isFinite && fontSize >= 6 && fontSize <= 36
        ? fontSize.toDouble()
        : null,
    color: color is String && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(color)
        ? color
        : '',
    align: align is String && const {'left', 'center', 'right'}.contains(align)
        ? align
        : '',
    bold: raw['bold'] == true,
    italic: raw['italic'] == true,
    underline: raw['underline'] == true,
  );
}

Map<String, Object> journalPageFieldStyleJson(JournalPageFieldStyle style) => {
  if (style.fontFamily.isNotEmpty) 'fontFamily': style.fontFamily,
  'fontSize': ?style.fontSize,
  if (style.color.isNotEmpty) 'color': style.color,
  if (style.align.isNotEmpty) 'align': style.align,
  if (style.bold) 'bold': true,
  if (style.italic) 'italic': true,
  if (style.underline) 'underline': true,
};

JournalPageEdges? readJournalEdges(Object? raw) {
  if (raw is! Map) return null;
  double? edge(String name) {
    final value = raw[name];
    return value is num && value.isFinite && value >= 0 && value <= 1008
        ? value.toDouble()
        : null;
  }

  final left = edge('left'),
      right = edge('right'),
      top = edge('top'),
      bottom = edge('bottom');
  if (left == null || right == null || top == null || bottom == null)
    return null;
  return (left: left, right: right, top: top, bottom: bottom);
}

class JournalPageSetup {
  const JournalPageSetup({
    this.paper = JournalPaper.letter,
    this.landscape = false,
    this.margins = JournalMargins.automatic,
    this.edges,
    this.binderGutter = 0,
    this.pageNumbers = JournalPageNumbers.none,
    this.chapterHeaders = false,
    this.hideFirstNumber = false,
    this.hideChapterNumbers = false,
    this.chapterTitleStyle = emptyPageFieldStyle,
    this.chapterTitleFormats = const {},
    this.headerNumberStyle = emptyPageFieldStyle,
    this.footerNumberStyle = emptyPageFieldStyle,
    this.headerHtml = '',
    this.footerHtml = '',
  });

  final JournalPaper paper;
  final bool landscape;
  final JournalMargins margins;
  final JournalPageEdges? edges;
  final double binderGutter;
  final JournalPageNumbers pageNumbers;
  final bool chapterHeaders;
  final bool hideFirstNumber, hideChapterNumbers;
  final JournalPageFieldStyle chapterTitleStyle,
      headerNumberStyle,
      footerNumberStyle;
  final String headerHtml, footerHtml;
  final Map<String, String> chapterTitleFormats;
  bool get hasHeaderOrFooter =>
      chapterHeaders ||
      pageNumbers != JournalPageNumbers.none ||
      headerHtml.isNotEmpty ||
      footerHtml.isNotEmpty;
  Map<String, double>? get edgeMap => edges == null
      ? null
      : {
          'left': edges!.left,
          'right': edges!.right,
          'top': edges!.top,
          'bottom': edges!.bottom,
        };
  JournalPageSetup withPageText(Map<Object?, Object?> fields) =>
      JournalPageSetup.fromJson({
        ...toJson(),
        'header_html': fields['header'],
        'footer_html': fields['footer'],
        'page_numbers': fields['pageNumbers'],
        'chapter_headers': fields['chapterHeaders'],
        'hide_first_number': fields['hideFirstNumber'],
        'hide_chapter_numbers': fields['hideChapterNumbers'],
        'chapter_title_style': fields['chapterTitleStyle'],
        'chapter_title_formats':
            fields['chapterTitleFormats'] ?? chapterTitleFormats,
        'header_number_style': fields['headerNumberStyle'],
        'footer_number_style': fields['footerNumberStyle'],
      });

  JournalPageSetup withEdges(JournalPageEdges? edges) => JournalPageSetup(
    paper: paper,
    landscape: landscape,
    margins: margins,
    edges: edges,
    binderGutter: binderGutter,
    pageNumbers: pageNumbers,
    chapterHeaders: chapterHeaders,
    headerHtml: headerHtml,
    footerHtml: footerHtml,
    hideFirstNumber: hideFirstNumber,
    hideChapterNumbers: hideChapterNumbers,
    chapterTitleStyle: chapterTitleStyle,
    chapterTitleFormats: chapterTitleFormats,
    headerNumberStyle: headerNumberStyle,
    footerNumberStyle: footerNumberStyle,
  );
  bool get fitsPaper {
    final margin = margins.points ?? 48;
    return binderGutter.isFinite &&
        binderGutter >= 0 &&
        (edges?.left ?? margin) + (edges?.right ?? margin) + binderGutter <=
            width - 36 &&
        (edges?.top ?? margin) + (edges?.bottom ?? margin) <= height - 36;
  }

  double get width => landscape ? paper.height : paper.width;
  double get height => landscape ? paper.width : paper.height;
  bool get isDefault =>
      paper == JournalPaper.letter &&
      !landscape &&
      margins == JournalMargins.automatic &&
      edges == null &&
      binderGutter == 0 &&
      !hasHeaderOrFooter;

  Map<String, Object?> toJson() => {
    'paper': paper.name,
    'landscape': landscape,
    'margins': margins.name,
    if (edges != null) 'edges': edgeMap,
    if (binderGutter != 0) 'binder_gutter': binderGutter,
    if (pageNumbers != JournalPageNumbers.none)
      'page_numbers': pageNumbers.name,
    if (chapterHeaders) 'chapter_headers': true,
    if (hideFirstNumber) 'hide_first_number': true,
    if (hideChapterNumbers) 'hide_chapter_numbers': true,
    if (chapterTitleStyle != emptyPageFieldStyle)
      'chapter_title_style': journalPageFieldStyleJson(chapterTitleStyle),
    if (chapterTitleFormats.isNotEmpty)
      'chapter_title_formats': chapterTitleFormats,
    if (headerNumberStyle != emptyPageFieldStyle)
      'header_number_style': journalPageFieldStyleJson(headerNumberStyle),
    if (footerNumberStyle != emptyPageFieldStyle)
      'footer_number_style': journalPageFieldStyleJson(footerNumberStyle),
    if (headerHtml.isNotEmpty) 'header_html': headerHtml,
    if (footerHtml.isNotEmpty) 'footer_html': footerHtml,
  };

  factory JournalPageSetup.fromJson(Object? value) {
    if (value is! Map) return const JournalPageSetup();
    final setup = JournalPageSetup(
      edges: readJournalEdges(value['edges']),
      pageNumbers:
          JournalPageNumbers.values
              .where((option) => option.name == value['page_numbers'])
              .firstOrNull ??
          JournalPageNumbers.none,
      chapterHeaders: value['chapter_headers'] == true,
      hideFirstNumber: value['hide_first_number'] == true,
      hideChapterNumbers: value['hide_chapter_numbers'] == true,
      chapterTitleStyle: _readPageFieldStyle(value['chapter_title_style']),
      chapterTitleFormats: _readChapterTitleFormats(
        value['chapter_title_formats'],
      ),
      headerNumberStyle: _readPageFieldStyle(value['header_number_style']),
      footerNumberStyle: _readPageFieldStyle(value['footer_number_style']),
      headerHtml: _readPageText(value['header_html']),
      footerHtml: _readPageText(value['footer_html']),
      paper:
          JournalPaper.values
              .where((paper) => paper.name == value['paper'])
              .firstOrNull ??
          JournalPaper.letter,
      landscape: value['landscape'] == true,
      margins:
          JournalMargins.values
              .where((margin) => margin.name == value['margins'])
              .firstOrNull ??
          JournalMargins.automatic,
    );
    final base = setup.fitsPaper ? setup : setup.withEdges(null);
    final gutter = value['binder_gutter'];
    if (gutter is! num || gutter == 0) return base;
    final withGutter = JournalPageSetup(
      paper: base.paper,
      landscape: base.landscape,
      margins: base.margins,
      edges: base.edges,
      binderGutter: gutter.toDouble(),
      pageNumbers: base.pageNumbers,
      chapterHeaders: base.chapterHeaders,
      hideFirstNumber: base.hideFirstNumber,
      hideChapterNumbers: base.hideChapterNumbers,
      chapterTitleStyle: base.chapterTitleStyle,
      chapterTitleFormats: base.chapterTitleFormats,
      headerNumberStyle: base.headerNumberStyle,
      footerNumberStyle: base.footerNumberStyle,
      headerHtml: base.headerHtml,
      footerHtml: base.footerHtml,
    );
    return withGutter.fitsPaper ? withGutter : base;
  }

  Map<String, Object> get printArguments => {
    if (!isDefault) ...{
      'pageWidth': width,
      'pageHeight': height,
      'landscape': landscape,
    },
    'pageMargin': ?margins.points,
  };

  @override
  bool operator ==(Object other) =>
      other is JournalPageSetup &&
      paper == other.paper &&
      landscape == other.landscape &&
      margins == other.margins &&
      edges == other.edges &&
      binderGutter == other.binderGutter &&
      pageNumbers == other.pageNumbers &&
      chapterHeaders == other.chapterHeaders &&
      hideFirstNumber == other.hideFirstNumber &&
      hideChapterNumbers == other.hideChapterNumbers &&
      chapterTitleStyle == other.chapterTitleStyle &&
      chapterTitleFormats.length == other.chapterTitleFormats.length &&
      chapterTitleFormats.entries.every(
        (entry) => other.chapterTitleFormats[entry.key] == entry.value,
      ) &&
      headerNumberStyle == other.headerNumberStyle &&
      footerNumberStyle == other.footerNumberStyle &&
      headerHtml == other.headerHtml &&
      footerHtml == other.footerHtml;

  @override
  int get hashCode => Object.hash(
    paper,
    landscape,
    margins,
    edges,
    binderGutter,
    pageNumbers,
    chapterHeaders,
    hideFirstNumber,
    hideChapterNumbers,
    chapterTitleStyle,
    Object.hashAllUnordered(
      chapterTitleFormats.entries.map(
        (entry) => Object.hash(entry.key, entry.value),
      ),
    ),
    headerNumberStyle,
    footerNumberStyle,
    headerHtml,
    footerHtml,
  );

  static String _readPageText(Object? value) =>
      value is String && value.length <= 8192 ? value : '';

  static Map<String, String> _readChapterTitleFormats(Object? value) {
    if (value is! Map) return const {};
    return Map.unmodifiable({
      for (final entry in value.entries)
        if (entry.key is String &&
            entry.key.length <= 8192 &&
            _readPageText(entry.value).isNotEmpty)
          entry.key as String: entry.value as String,
    });
  }
}
