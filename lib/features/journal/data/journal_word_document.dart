import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:docx_creator/docx_creator.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';
import 'package:image/image.dart' as raster;

import 'journal_drop_cap.dart';
import 'journal_page_setup.dart';
import 'journal_image.dart';
import 'journal_table_layout.dart';
import 'journal_word_spacing.dart';

part 'journal_word_section.dart';

DocxBuiltDocument journalWordDocument(
  String source, {
  bool forPdf = false,
  Uint8List? explora,
  Uint8List? almendraDisplay,
  JournalPageSetup pageSetup = const JournalPageSetup(),
}) {
  final body = html.parse(source).body!;
  // A complete HTML book uses semantic wrappers around its real paragraphs.
  // Convert only its linked contents navigation into a live Word TOC.
  for (final nav in body.querySelectorAll('nav').toList()) {
    if (nav.querySelector('a[href^="#"]') == null) continue;
    nav.replaceWith(
      dom.Element.tag('div')..attributes['data-journal-toc'] = 'true',
    );
  }
  final chapterHeadingLevel = _prepareWordOutline(body);
  final document = DocxDocumentBuilder();
  if (!forPdf) _registerNotes(body, document);
  _configureJournalWordSection(
    document,
    pageSetup,
    forPdf,
    chapterHeadingLevel,
  );
  final margin = pageSetup.margins.points ?? 72;
  final imageArea = (
    width:
        pageSetup.width -
        (pageSetup.edges?.left ?? margin) -
        (pageSetup.edges?.right ?? margin),
    height:
        pageSetup.height -
        (pageSetup.edges?.top ?? margin) -
        (pageSetup.edges?.bottom ?? margin),
  );
  for (final block in _blocks(
    body.nodes,
    _WordStyle(forPdf: forPdf, imageArea: imageArea),
  )) {
    document.add(block);
  }
  _addJournalWordDecorativeFonts(document, explora, almendraDisplay);
  return document.build();
}

String? _recognizedDropCapFont(Map<Object, String> attributes) {
  final font = attributes['data-journal-drop-cap-font'];
  return const {'Explora', 'Almendra Display'}.contains(font) ? font : null;
}

int _prepareWordOutline(dom.Element body) {
  const levels = {'section': 1, 'chapter': 2, 'subchapter': 3};
  final headings = body.querySelectorAll('h1,h2,h3,h4,h5,h6');
  if (!headings.any(
    (heading) => levels.containsKey(heading.attributes['data-journal-outline']),
  )) {
    return 1;
  }
  var hasChapter = false;
  for (final heading in headings) {
    final level =
        levels[heading.attributes['data-journal-outline']] ??
        (heading.localName == 'h1' ||
                heading.attributes['data-journal-section'] == 'true'
            ? 2
            : 3);
    heading.attributes['data-word-heading-level'] = '$level';
    hasChapter |= level == 2;
  }
  for (final contents in body.querySelectorAll(
    'div[data-journal-toc="true"]',
  )) {
    contents.attributes['data-word-outline'] = 'true';
  }
  return hasChapter ? 2 : 1;
}

Iterable<DocxParagraph> _pageTextBlocks(String source, {required bool forPdf}) {
  final style = _WordStyle(forPdf: forPdf);
  return html
      .parseFragment(source)
      .children
      .where((block) => block.localName == 'p')
      .map((block) => _paragraph(block.nodes, style.forElement(block)));
}

class _ChapterTitleField extends DocxInline {
  const _ChapterTitleField(this.level);

  final int level;

  @override
  void accept(DocxVisitor visitor) => visitor.visitText(this);

  @override
  void buildXml(XmlBuilder builder) {
    builder.element(
      'w:fldSimple',
      attributes: {'w:instr': 'STYLEREF "Heading $level"'},
    );
  }
}

void _registerNotes(dom.Element body, DocxDocumentBuilder document) {
  var footnotes = 0, endnotes = 0;
  for (final element in body.querySelectorAll('sup[data-journal-note]')) {
    final text = element.attributes['data-journal-note-text'];
    if (text == null || text.trim().isEmpty) continue;
    final content = [
      for (final line in text.split('\n')) DocxParagraph.text(line),
    ];
    switch (element.attributes['data-journal-note']) {
      case 'footnote':
        element.attributes['data-word-note-id'] = '${++footnotes}';
        document.addFootnote(
          DocxFootnote(footnoteId: footnotes, content: content),
        );
      case 'endnote':
        element.attributes['data-word-note-id'] = '${++endnotes}';
        document.addEndnote(DocxEndnote(endnoteId: endnotes, content: content));
    }
  }
}

bool _wordHasAncestor(dom.Element node, Set<String> tags) {
  for (var parent = node.parent; parent != null; parent = parent.parent) {
    if (tags.contains(parent.localName)) return true;
  }
  return false;
}

Iterable<dom.Element> _wordContentsHeadings(dom.Element node) {
  var root = node;
  while (root.parent != null) {
    root = root.parent!;
  }
  return root
      .querySelectorAll('h1,h2,h3,h4,h5,h6')
      .where(
        (heading) =>
            !_wordHasAncestor(heading, const {
              'table',
              'header',
              'footer',
              'nav',
            }) &&
            heading.text.trim().isNotEmpty,
      );
}

const _paragraphTags = {
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'pre',
  'blockquote',
};
const _containerTags = {
  'div',
  'section',
  'article',
  'main',
  'header',
  'footer',
  'nav',
  'aside',
  'figure',
  'figcaption',
};
const _blockTags = {
  ..._paragraphTags,
  ..._containerTags,
  'ul',
  'ol',
  'table',
  'hr',
};
final _htmlSpace = RegExp(r'[ \t\r\n\f]+');

List<DocxBlock> _blocks(
  List<dom.Node> nodes,
  _WordStyle style, {
  bool allowDropCap = true,
}) {
  final result = <DocxBlock>[];
  final pending = <dom.Node>[];
  void flush() {
    if (pending.any(
      (node) => node is dom.Element || node.text?.trim().isNotEmpty == true,
    )) {
      result.add(_paragraph(pending, style));
    }
    pending.clear();
  }

  for (final node in nodes) {
    if (node is! dom.Element || !_blockTags.contains(node.localName)) {
      pending.add(node);
      continue;
    }
    flush();
    final next = style.forElement(node);
    final tag = node.localName;
    if (tag == 'div' && node.attributes['data-journal-page-break'] == 'true') {
      result.add(const DocxParagraph(pageBreakBefore: true));
    } else if (tag == 'div' && node.attributes['data-journal-toc'] == 'true') {
      result.add(DocxParagraph.text('Table of Contents'));
      result.add(
        DocxTableOfContents(
          cachedContent: [
            for (final heading in _wordContentsHeadings(node))
              DocxParagraph.text(heading.text.trim()),
          ],
          instruction: node.attributes['data-word-outline'] == 'true'
              ? r'TOC \o "1-3" \h \z \u'
              : r'TOC \o "1-6" \h \z \u',
        ),
      );
    } else if (_containerTags.contains(tag) || tag == 'blockquote') {
      result.addAll(_blocks(node.nodes, next, allowDropCap: allowDropCap));
    } else if (tag == 'ul' || tag == 'ol') {
      result.add(
        DocxList(
          items: _listItems(node, next),
          isOrdered: tag == 'ol',
          startIndex: int.tryParse(node.attributes['start'] ?? '') ?? 1,
        ),
      );
    } else if (tag == 'table') {
      final margins = readJournalCellPadding(
        node.attributes[journalCellPaddingAttribute],
      )?.map((points) => (points * 20).round()).toList();
      result.add(
        _JournalWordTable(
          gridColumns: journalTableColumnWidths(
            node,
          )?.map((width) => width * 15).toList(),
          rows: [
            for (final row in node.querySelectorAll('tr'))
              DocxTableRow(
                cells: [
                  for (final cell in row.children.where(
                    (child) => const {'td', 'th'}.contains(child.localName),
                  ))
                    _wordTableCell(cell, next, margins),
                ],
              ),
          ],
        ),
      );
    } else if (tag == 'hr') {
      result.add(const DocxParagraph(borderBottomSide: DocxBorderSide()));
    } else {
      final heading = _wordHasAncestor(node, const {'header', 'footer', 'nav'})
          ? null
          : int.tryParse(
              node.attributes['data-word-heading-level'] ?? tag!.substring(1),
            );
      final paragraph = _paragraph(
        node.nodes,
        next,
        heading: heading,
        pageBreakBefore: node.attributes['data-journal-section'] == 'true',
      );
      final selectedCap = allowDropCap && tag == 'p'
          ? _leadingDropCap(node, next, paragraph)
          : null;
      if (allowDropCap &&
          tag == 'p' &&
          node.attributes['data-journal-drop-cap'] == '2') {
        result.addAll(
          _dropCap(
            paragraph,
            forPdf: style.forPdf,
            fontFamily: _recognizedDropCapFont(node.attributes),
          ),
        );
      } else if (selectedCap != null) {
        result.addAll(selectedCap);
      } else {
        result.add(paragraph);
      }
    }
  }
  flush();
  return result;
}

DocxTableCell _wordTableCell(
  dom.Element cell,
  _WordStyle style,
  List<int>? tableMargins,
) {
  final margins =
      readJournalCellPadding(
        cell.attributes[journalCellPaddingAttribute],
      )?.map((points) => (points * 20).round()).toList() ??
      tableMargins;
  return DocxTableCell(
    width: _cellWidth(cell),
    marginTop: margins?[0],
    marginRight: margins?[1],
    marginBottom: margins?[2],
    marginLeft: margins?[3],
    colSpan: (int.tryParse(cell.attributes['colspan'] ?? '') ?? 1).clamp(
      1,
      100,
    ),
    rowSpan: (int.tryParse(cell.attributes['rowspan'] ?? '') ?? 1).clamp(
      1,
      100,
    ),
    children: _blocks(cell.nodes, style.forElement(cell), allowDropCap: false),
    borderTop: _cellBorder(cell, 'top'),
    borderBottom: _cellBorder(cell, 'bottom'),
    borderLeft: _cellBorder(cell, 'left'),
    borderRight: _cellBorder(cell, 'right'),
  );
}

DocxBorderSide? _cellBorder(dom.Element cell, String edge) {
  final style = cell.attributes['style'] ?? '';
  final hidden = cell.attributes['data-journal-borders']?.split(' ') ?? [];
  return hidden.contains(edge) ||
          RegExp(
            '(?:^|;)\\s*border-$edge-style\\s*:\\s*(?:hidden|none)\\b',
          ).hasMatch(style)
      ? const DocxBorderSide.none()
      : null;
}

Iterable<DocxListItem> _listElements(
  dom.Element list,
  _WordStyle style,
  int level,
) sync* {
  for (final item in list.children.where((node) => node.localName == 'li')) {
    for (final block in _blocks(
      item.nodes,
      style.forElement(item),
      allowDropCap: false,
    )) {
      if (block is DocxParagraph) {
        yield DocxListItem(block.children, level: level);
      } else if (block is DocxList) {
        for (final child in block.items) {
          yield child.copyWith(
            level: (level + child.level + 1).clamp(0, 8),
            overrideStyle:
                child.overrideStyle ??
                (block.isOrdered ? DocxListStyle.decimal : DocxListStyle.disc),
          );
        }
      }
    }
  }
}

List<DocxListItem> _listItems(dom.Element list, _WordStyle style) =>
    _listElements(list, style, 0).toList();

DocxParagraph _paragraph(
  List<dom.Node> nodes,
  _WordStyle style, {
  int? heading,
  bool pageBreakBefore = false,
}) {
  return _RulerParagraph(
    stops: style.stops,
    indentRight: style.rightIndent,
    indentFirstLine: style.firstIndent,
    styleId: heading == null ? null : 'Heading$heading',
    pageBreakBefore: pageBreakBefore,
    align: style.format.textAlign ?? DocxAlign.left,
    indentLeft: style.indent,
    spacingBefore: style.spacing.before,
    spacingAfter: style.spacing.after,
    lineSpacing: style.spacing.lines,
    children: _inlines(nodes, style).toList(),
  );
}

class _RulerParagraph extends DocxParagraph {
  _RulerParagraph({
    required this.stops,
    super.styleId,
    super.pageBreakBefore,
    super.align,
    super.indentLeft,
    super.indentRight,
    super.indentFirstLine,
    super.spacingBefore,
    super.spacingAfter,
    super.lineSpacing,
    required super.children,
  });
  final List<int> stops;
  @override
  void buildXml(XmlBuilder builder) {
    if (stops.isEmpty && (indentFirstLine ?? 0) >= 0) {
      super.buildXml(builder);
      return;
    }
    final fragment = XmlBuilder();
    super.buildXml(fragment);
    final p = fragment.buildFragment().children.whereType<XmlElement>().single;
    final props =
        p.getElement('w:pPr') ?? XmlElement(XmlName.parts('pPr', prefix: 'w'));
    if (props.parent == null) p.children.insert(0, props);
    if (stops.isNotEmpty) {
      final tabs = XmlElement(XmlName.parts('tabs', prefix: 'w'), [], [
        for (final stop in stops)
          XmlElement(XmlName.parts('tab', prefix: 'w'), [
            XmlAttribute(XmlName.parts('val', prefix: 'w'), 'left'),
            XmlAttribute(
              XmlName.parts('pos', prefix: 'w'),
              (stop * 15).toString(),
            ),
          ]),
      ]);
      final after = props.children.indexWhere(
        (n) =>
            n is XmlElement &&
            const {'spacing', 'ind', 'jc', 'outlineLvl'}.contains(n.name.local),
      );
      props.children.insert(after < 0 ? props.children.length : after, tabs);
    }
    if ((indentFirstLine ?? 0) < 0) {
      final ind = props.getElement('w:ind');
      ind?.removeAttribute('w:firstLine');
      ind?.setAttribute('w:hanging', (-indentFirstLine!).toString());
    }
    builder.xml(p.toXmlString());
  }
}

final _initialPunctuation = RegExp(r'^[\s\p{P}]*', unicode: true);
final _initialCharacter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _closingPunctuation = RegExp(r'^[\p{Pe}\p{Pf}\p{Po}]*', unicode: true);

List<DocxBlock>? _leadingDropCap(
  dom.Element element,
  _WordStyle style,
  DocxParagraph paragraph,
) {
  final first = journalLeadingDropCap(element);
  if (first == null) return null;
  final index = element.nodes.indexOf(first);
  final firstRun = _inlines(
    first.nodes,
    style,
  ).whereType<DocxText>().firstOrNull;
  if (firstRun == null) return null;
  final remaining = _inlines(element.nodes.sublist(index + 1), style).toList();
  return [
    for (final node in element.nodes.take(index))
      if (node is dom.Element && node.localName == 'br')
        paragraph.copyWith(children: const [], spacingAfter: 0),
    ..._withDropCap(
      paragraph,
      first.text.replaceAll(_htmlSpace, ' '),
      remaining,
      style.forPdf,
      _recognizedDropCapFont(first.attributes) ?? firstRun.fontFamily,
      null,
      chosenSize: firstRun.fontSize,
    ),
  ];
}

List<DocxBlock> _dropCap(
  DocxParagraph paragraph, {
  required bool forPdf,
  String? fontFamily,
}) {
  final prefix = StringBuffer();
  final children = paragraph.children;
  for (var i = 0; i < children.length; i++) {
    final run = children[i];
    if (run is! DocxText) break;
    final start = _initialPunctuation.firstMatch(run.content)!.end;
    prefix.write(run.content.substring(0, start));
    if (start == run.content.length) continue;
    final letter = run.content.substring(start).characters.first;
    if (!_initialCharacter.hasMatch(letter)) break;
    final afterLetter = run.content.substring(start + letter.length);
    final punctuation = _closingPunctuation.firstMatch(afterLetter)!.end;
    final trailingText = afterLetter.substring(punctuation);
    final remaining = [
      if (trailingText.isNotEmpty) run.copyWith(content: trailingText),
      ...children.skip(i + 1),
    ];
    return _withDropCap(
      paragraph,
      prefix.toString().trimLeft() +
          letter +
          afterLetter.substring(0, punctuation),
      remaining,
      forPdf,
      fontFamily ?? run.fontFamily,
      run.fontSize,
    );
  }
  return [paragraph];
}

List<DocxBlock> _withDropCap(
  DocxParagraph paragraph,
  String text,
  List<DocxInline> remaining,
  bool forPdf,
  String? fontFamily,
  double? fontSize, {
  double? chosenSize,
}) {
  final lineHeight = (paragraph.lineSpacing ?? 276) / 240;
  return [
    DocxDropCap(
      letter: text,
      lines: 2,
      fontFamily: fontFamily,
      fontSize:
          chosenSize ?? ((fontSize ?? 12) * lineHeight * 2.15).clamp(18, 144),
      hSpace: 60,
      restOfParagraph: forPdf ? remaining : const [],
    ),
    if (!forPdf && remaining.isNotEmpty)
      paragraph.copyWith(children: remaining),
  ];
}

Iterable<DocxInline> _inlines(List<dom.Node> nodes, _WordStyle style) sync* {
  for (final node in nodes) {
    if (node is dom.Element) {
      final reference = node.localName == 'sup'
          ? int.tryParse(node.attributes['data-word-note-id'] ?? '')
          : null;
      if (reference != null && !style.forPdf) {
        if (node.attributes['data-journal-note'] == 'footnote') {
          yield DocxFootnoteRef(footnoteId: reference);
        } else {
          yield DocxEndnoteRef(endnoteId: reference);
        }
        continue;
      }
      if (node.localName == 'span' &&
          node.attributes['data-journal-tab'] == 'true' &&
          node.text == '\t') {
        yield const DocxTab();
      } else if (node.localName == 'br') {
        yield DocxLineBreak();
      } else if (node.localName == 'img') {
        final image = readJournalImage(node.attributes['src']);
        if (image == null) continue;
        final ratio = image.height / image.width;
        final width =
            (journalImageDisplayWidth(
                      node.attributes['width'],
                      style: node.attributes['style'],
                    ) *
                    .75)
                .clamp(1.0, style.imageArea.width);
        final fit = width.clamp(
          1.0,
          style.imageArea.height / ratio >= 1
              ? style.imageArea.height / ratio
              : 1.0,
        );
        final flow = node.attributes['data-journal-flow'];
        final anchor = node.attributes['data-journal-anchor']?.split(' ');
        if (journalFloatingStyles.contains(flow) &&
            anchor != null &&
            anchor.length == 3) {
          final x = double.tryParse(anchor[1]), y = double.tryParse(anchor[2]);
          if (x != null && y != null && x.isFinite && y.isFinite) {
            yield _WrappedJournalImage(
              bytes: image.bytes,
              extension: image.extension,
              width: fit,
              height: fit * ratio,
              altText: node.attributes['alt'],
              x: x * .75,
              y: y * .75,
              textWrap: switch (flow) {
                'tight' => DocxTextWrap.tight,
                'through' => DocxTextWrap.through,
                'top-bottom' => DocxTextWrap.topAndBottom,
                'behind' => DocxTextWrap.behindText,
                'front' => DocxTextWrap.inFrontOfText,
                _ => DocxTextWrap.square,
              },
            );
            continue;
          }
        }
        yield DocxInlineImage(
          bytes: image.bytes,
          extension: image.extension,
          width: fit,
          height: fit * ratio,
          altText: node.attributes['alt'],
        );
      } else {
        yield* _inlines(node.nodes, style.forElement(node));
      }
    } else if (node is dom.Text) {
      final lines = style.preformatted
          ? node.data.split('\n')
          : [node.data.replaceAll(_htmlSpace, ' ')];
      for (var i = 0; i < lines.length; i++) {
        if (i > 0) yield DocxLineBreak();
        if (lines[i].isNotEmpty) yield style.text(lines[i]);
      }
    }
  }
}

/// Tight and Through require a wrap polygon in WordprocessingDrawing.
class _WrappedJournalImage extends DocxInlineImage {
  _WrappedJournalImage({
    required super.bytes,
    required super.extension,
    required super.width,
    required super.height,
    required super.altText,
    required super.x,
    required super.y,
    required super.textWrap,
  }) : super(
         positionMode: DocxDrawingPosition.floating,
         hPositionFrom: DocxHorizontalPositionFrom.page,
         vPositionFrom: DocxVerticalPositionFrom.page,
       );
  @override
  void buildXml(XmlBuilder builder) {
    if (textWrap != DocxTextWrap.tight && textWrap != DocxTextWrap.through) {
      super.buildXml(builder);
      return;
    }
    final xml = XmlBuilder();
    super.buildXml(xml);
    final drawing = xml.buildFragment();
    final wrap = drawing.descendants
        .whereType<XmlElement>()
        .where(
          (e) => e.name.local == 'wrapThrough' || e.name.local == 'wrapTight',
        )
        .firstOrNull;
    if (wrap != null) {
      final points = _wrapPolygon();
      final polygon = XmlBuilder()
        ..element('wp:wrapPolygon', attributes: {'edited': '0'});
      final path = polygon
          .buildFragment()
          .children
          .whereType<XmlElement>()
          .single;
      for (int i = 0; i < points.length; i++) {
        path.children.add(
          XmlElement(XmlName.parts(i == 0 ? 'start' : 'lineTo', prefix: 'wp'), [
            XmlAttribute(XmlName('x'), points[i].$1.toString()),
            XmlAttribute(XmlName('y'), points[i].$2.toString()),
          ]),
        );
      }
      wrap.children.add(path.copy());
    }
    for (final run in drawing.children.whereType<XmlElement>()) {
      builder.xml(run.toXmlString());
    }
  }

  List<(int, int)> _wrapPolygon() {
    const rectangle = [(0, 0), (21600, 0), (21600, 21600), (0, 21600), (0, 0)];
    if (extension != 'png') return rectangle;
    final bitmap = raster.decodePng(bytes);
    if (bitmap == null || !bitmap.hasAlpha) return rectangle;
    const n = 40, stride = n + 1;
    final cells = List.generate(
      n,
      (row) => List.generate(
        n,
        (col) =>
            bitmap
                .getPixel(
                  ((col + .5) * bitmap.width / n).floor(),
                  ((row + .5) * bitmap.height / n).floor(),
                )
                .aNormalized >=
            .0625,
      ),
    );
    if (textWrap == DocxTextWrap.tight) {
      for (final row in cells) {
        final a = row.indexOf(true), b = row.lastIndexOf(true);
        if (a >= 0) row.fillRange(a, b + 1, true);
      }
    }
    final edges = <int, List<int>>{};
    void edge(int a, int b) => (edges[a] ??= []).add(b);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!cells[y][x]) continue;
        final p = y * stride + x;
        if (y == 0 || !cells[y - 1][x]) edge(p, p + 1);
        if (x == n - 1 || !cells[y][x + 1]) edge(p + 1, p + stride + 1);
        if (y == n - 1 || !cells[y + 1][x]) edge(p + stride + 1, p + stride);
        if (x == 0 || !cells[y][x - 1]) edge(p + stride, p);
      }
    }
    final vertices = <int>[];
    while (edges.isNotEmpty) {
      final start = edges.keys.first;
      var v = start;
      vertices.add(start);
      do {
        final next = edges[v]!;
        final end = next.removeLast();
        if (next.isEmpty) edges.remove(v);
        vertices.add(end);
        v = end;
      } while (v != start);
      // Word accepts one closed path. Retrace the bridge between boundaries.
      if (vertices.first != start) vertices.add(vertices.first);
    }
    return vertices.isEmpty
        ? rectangle
        : [
            for (final v in vertices)
              ((v % stride) * 21600 ~/ n, (v ~/ stride) * 21600 ~/ n),
          ];
  }
}

class _WordStyle {
  _WordStyle({
    this.format = const DocxStyleContext(),
    this.family = 'Georgia',
    this.preformatted = false,
    this.indent,
    this.rightIndent,
    this.firstIndent,
    this.stops = const [],
    this.spacing = const JournalWordSpacing(),
    this.forPdf = false,
    this.enlarged = false,
    this.dropCapFont,
    this.imageArea = (width: 468, height: 648),
  });

  final DocxStyleContext format;
  final String family;
  final bool preformatted;
  final int? indent, rightIndent, firstIndent;
  final List<int> stops;
  final JournalWordSpacing spacing;
  final bool forPdf;
  final bool enlarged;
  final String? dropCapFont;
  final ({double width, double height}) imageArea;

  _WordStyle forElement(dom.Element node) {
    final css = node.attributes['style'] ?? '';
    final properties = Map.fromEntries(
      css.split(';').where((entry) => entry.contains(':')).map((entry) {
        final colon = entry.indexOf(':');
        return MapEntry(
          entry.substring(0, colon).trim().toLowerCase(),
          entry.substring(colon + 1).trim(),
        );
      }),
    );
    final tag = node.localName;
    final selectedCap =
        tag == 'span' &&
        const {
          'start',
          'inline',
        }.contains(node.attributes['data-journal-drop-cap-text']);
    var next = format.mergeWith(tag == 'th' ? 'strong' : tag, css, _color);
    if (tag == 'a') {
      final href = node.attributes['href'];
      final scheme = Uri.tryParse(href ?? '')?.scheme.toLowerCase();
      if (const {'https', 'http', 'mailto', 'studybible'}.contains(scheme)) {
        next = next.copyWith(href: href, colorHex: next.colorHex ?? '0563C1');
      }
    }
    if (tag == 'mark' && !properties.containsKey('background-color')) {
      next = next.copyWith(highlight: DocxHighlight.yellow);
    }
    final chosen = properties['font-family']
        ?.split(',')
        .first
        .trim()
        .replaceAll(RegExp(r"""^['"]|['"]$"""), '');
    final font = switch (chosen?.toLowerCase()) {
      'serif' => 'Georgia',
      'sans-serif' => 'Arial',
      'monospace' => 'Courier New',
      _ => chosen,
    };
    return _WordStyle(
      format: next,
      family: font ?? (tag == 'pre' || tag == 'code' ? 'Courier New' : family),
      preformatted:
          preformatted || tag == 'pre' || node.classes.contains('lesson-entry'),
      indent:
          journalCssTwips(properties['margin-left']) ??
          (tag == 'blockquote' ? (indent ?? 0) + 300 : indent),
      rightIndent: journalCssTwips(properties['margin-right']) ?? rightIndent,
      firstIndent: journalCssTwips(properties['text-indent']) ?? firstIndent,
      stops:
          node.attributes['data-journal-stops']
              ?.split(' ')
              .map(int.tryParse)
              .whereType<int>()
              .where((n) => n > 0 && n <= 1800)
              .take(64)
              .toList() ??
          stops,
      spacing: spacing.forProperties(properties),
      forPdf: forPdf,
      imageArea: imageArea,
      enlarged: enlarged || selectedCap,
      dropCapFont: selectedCap
          ? _recognizedDropCapFont(node.attributes) ?? dropCapFont
          : dropCapFont,
    );
  }

  DocxText text(String value) => DocxText(
    value,
    fontFamily: dropCapFont ?? family,
    fontSize: format.fontSize ?? (enlarged ? 36.0 : null),
    fontWeight: format.fontWeight,
    fontStyle: format.fontStyle,
    decorations: format.decorations,
    highlight: format.highlight,
    shadingFill: format.shadingFill,
    color: format.colorHex == null ? null : DocxColor(format.colorHex!),
    href: format.href,
    isSuperscript: format.isSuperscript,
    isSubscript: format.isSubscript,
  );
}

String? _color(String value) {
  final input = value.trim();
  final hex = RegExp(
    r'^#([\da-f]{3}|[\da-f]{6})$',
    caseSensitive: false,
  ).firstMatch(input)?.group(1);
  if (hex != null) {
    return hex.length == 6 ? hex : hex.split('').map((c) => '$c$c').join();
  }
  final rgb = RegExp(r'^rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)').firstMatch(input);
  if (rgb == null) return null;
  return [1, 2, 3]
      .map(
        (i) =>
            int.parse(rgb[i]!).clamp(0, 255).toRadixString(16).padLeft(2, '0'),
      )
      .join();
}

int? _cellWidth(dom.Element cell) {
  final raw = cell.attributes['colwidth'];
  if (raw == null || !RegExp(r'^\d+(,\d+)*$').hasMatch(raw)) return null;
  final widths = raw.split(',').map(int.parse).toList();
  final span = int.tryParse(cell.attributes['colspan'] ?? '') ?? 1;
  if (widths.length != span || widths.any((width) => width <= 0)) return null;
  return widths.fold<int>(0, (sum, width) => sum + width) * 15;
}

/// Word requires explicit continuation cells under vertical merges. The
/// Journal/editor model omits those cells, as HTML tables do.
class _JournalWordTable extends DocxTable {
  const _JournalWordTable({required super.rows, super.gridColumns});

  @override
  void buildXml(XmlBuilder builder) {
    final temporary = XmlBuilder();
    super.buildXml(temporary);
    final table = temporary
        .buildFragment()
        .children
        .whereType<XmlElement>()
        .single;
    final outputRows = table.findElements('w:tr').toList();
    final active = <int, ({int endRow, int span, XmlElement properties})>{};
    for (var index = 0; index < rows.length; index++) {
      final outputRow = outputRows[index];
      final originalCells = outputRow.findElements('w:tc').toList();
      final arranged = <XmlElement>[];
      var column = 0;
      void continuations() {
        while (true) {
          final merge = active[column];
          if (merge == null || merge.endRow <= index) break;
          final properties = merge.properties.copy();
          properties.getElement('w:vMerge')!.setAttribute('w:val', 'continue');
          arranged.add(
            XmlElement(XmlName.parts('tc', prefix: 'w'), [], [
              properties,
              XmlElement(XmlName.parts('p', prefix: 'w')),
            ]),
          );
          column += merge.span;
        }
      }

      for (
        var cellIndex = 0;
        cellIndex < rows[index].cells.length;
        cellIndex++
      ) {
        continuations();
        final cell = rows[index].cells[cellIndex];
        final outputCell = originalCells[cellIndex];
        arranged.add(outputCell);
        if (cell.rowSpan > 1) {
          active[column] = (
            endRow: index + cell.rowSpan,
            span: cell.colSpan,
            properties: outputCell.getElement('w:tcPr')!.copy(),
          );
        }
        column += cell.colSpan;
      }
      continuations();
      for (final cell in originalCells) {
        cell.remove();
      }
      outputRow.children.addAll(arranged);
      active.removeWhere((_, merge) => merge.endRow <= index + 1);
    }
    builder.xml(table.toXmlString());
  }
}
