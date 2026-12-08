import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'journal_image.dart';
import 'journal_html_styles.dart';
import 'journal_preserved_html.dart';
import 'journal_page_setup.dart';
import 'journal_repository.dart';
import 'journal_paragraph_metadata.dart';
import 'journal_table_layout.dart';

/// Journal content and links, including the legacy JSON file representation.
class JournalDocumentFile {
  const JournalDocumentFile({
    required this.title,
    required this.html,
    required this.links,
    required this.annotations,
    this.pageSetup = const JournalPageSetup(),
    this.position = '{}',
  });

  static const maxBytes = 10 * 1024 * 1024;
  final String title, html;
  final String position;
  final List<JournalContext> links;
  final List<JournalLessonAnnotation> annotations;
  final JournalPageSetup pageSetup;

  String encode() => jsonEncode({
    'format': 'Biblical Heritage Journal',
    'version': 1,
    'independentHeading': true,
    'title': title,
    'html': html,
    if (JournalDocument.decodePosition(position)['styles']
        case final List styles when styles.isNotEmpty)
      'styles': styles,
    if (!pageSetup.isDefault) 'page_setup': pageSetup.toJson(),
    'links': [
      for (final link in links)
        {'key': link.key, 'label': link.label, 'uri': link.uri},
    ],
    'annotations': [
      for (final entry in annotations)
        {
          'lesson_date': entry.date.toIso8601String().substring(0, 10),
          'block': entry.block,
          'kind': entry.kind.name,
          'anchor': entry.anchor,
          'text': entry.text,
        },
    ],
  });

  factory JournalDocumentFile.decode(String source) =>
      _decode(source, sanitizeHtml: true);

  // Database snapshots hold the same editor HTML as the current document.
  static JournalDocumentFile decodeSavedSnapshot(String source) =>
      _decode(source, sanitizeHtml: false);

  static JournalDocumentFile _decode(
    String source, {
    required bool sanitizeHtml,
  }) {
    try {
      final data = jsonDecode(source);
      if (data is! Map<String, dynamic> ||
          data['format'] != 'Biblical Heritage Journal' ||
          data['version'] != 1) {
        throw const FormatException();
      }
      final title = data['title'] as String, body = data['html'] as String;
      final heading = data['independentHeading'] == true
          ? ''
          : JournalDocument.legacyHeading(title, body);
      return JournalDocumentFile(
        title: title,
        html: heading + (sanitizeHtml ? cleanHtml(body) : body),
        position: data['styles'] is List
            ? jsonEncode({'styles': data['styles']})
            : '{}',
        pageSetup: JournalPageSetup.fromJson(data['page_setup']),
        links: [
          for (final link
              in (data['links'] as List).cast<Map<String, dynamic>>())
            JournalContext(
              link['key'] as String,
              link['label'] as String,
              uri: _safeUri(link['uri'] as String),
            ),
        ],
        annotations: [
          for (final entry
              in (data['annotations'] as List).cast<Map<String, dynamic>>())
            JournalLessonAnnotation.row(entry),
        ],
      );
    } catch (_) {
      throw const FormatException(
        'Choose an editable Biblical Heritage Journal file.',
      );
    }
  }

  static String _safeUri(String value) {
    final uri = Uri.tryParse(value);
    return const {'http', 'https', 'mailto', 'studybible'}.contains(uri?.scheme)
        ? value
        : '';
  }

  static String cleanHtml(String source) {
    if (journalIsCompleteHtml(source)) return journalPreserveHtml(source);
    const tags = {
      'a',
      'b',
      'blockquote',
      'br',
      'code',
      'col',
      'colgroup',
      'del',
      'div',
      'em',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'hr',
      'img',
      'i',
      'li',
      'mark',
      'ol',
      'p',
      'pre',
      's',
      'span',
      'strike',
      'strong',
      'sub',
      'sup',
      'table',
      'tbody',
      'td',
      'th',
      'thead',
      'tr',
      'u',
      'ul',
    };

    final fragment = html_parser.parseFragment(source);
    final safeCss = RegExp(
      r'''^[#()a-z0-9., '"%+\-]+$''',
      caseSensitive: false,
    );
    final forbiddenCss = RegExp(
      r'url\s*\(|expression\s*\(|var\s*\(',
      caseSensitive: false,
    );
    for (final element in fragment.querySelectorAll('*')) {
      if (!tags.contains(element.localName)) {
        element.remove();
        continue;
      }
      final old = Map.of(element.attributes);
      element.attributes.clear();
      final noteKind = old['data-journal-note'];
      final noteText = old['data-journal-note-text'];
      if (element.localName == 'sup' &&
          (noteKind == 'footnote' || noteKind == 'endnote') &&
          noteText != null &&
          noteText.trim().isNotEmpty) {
        element.attributes['data-journal-note'] = noteKind!;
        element.attributes['data-journal-note-text'] = noteText;
        element.nodes.clear();
        continue;
      }
      if (element.localName == 'div' && old['data-journal-toc'] == 'true') {
        element.attributes['data-journal-toc'] = 'true';
        element.nodes.clear();
        continue;
      }
      if (element.localName == 'div' &&
          old['data-journal-page-break'] == 'true') {
        element.attributes['data-journal-page-break'] = 'true';
        element.nodes.clear();
        continue;
      }
      if (old['data-journal-section'] == 'true' &&
          RegExp(r'^h[1-6]$').hasMatch(element.localName ?? '')) {
        element.attributes['data-journal-section'] = 'true';
      }
      final outline = old['data-journal-outline'];
      if (const {'section', 'chapter', 'subchapter'}.contains(outline) &&
          RegExp(r'^h[1-6]$').hasMatch(element.localName ?? '')) {
        element.attributes['data-journal-outline'] = outline!;
      }
      if (element.localName == 'img') {
        final src = old['src'];
        final image = readJournalImage(src);
        if (image == null) {
          element.remove();
        } else {
          element.attributes['src'] = src!;
          final shape = old['data-journal-shape'];
          if (shape != null && _shape.hasMatch(shape)) {
            element.attributes['data-journal-shape'] = shape;
          }
          final wrap = old['data-journal-wrap'];
          if (!_restorePagePlacement(element, old, journalFloatingStyles) &&
              (wrap == 'left' || wrap == 'right')) {
            element.attributes['data-journal-wrap'] = wrap!;
          }
          element.attributes['width'] = journalImageDisplayWidth(
            old['width'],
            style: old['style'],
            fallback: image.width.clamp(1, 320),
          ).toString();
          element.attributes['alt'] = String.fromCharCodes(
            (old['alt'] ?? '').runes.take(120),
          );
        }
        continue;
      }
      if (element.localName == 'a') {
        final safe = _safeUri(old['href'] ?? '');
        if (safe.isNotEmpty) element.attributes['href'] = safe;
      }
      restoreJournalParagraphMetadata(element, old);
      if (element.localName == 'p' && old['data-journal-drop-cap'] == '2') {
        element.attributes['data-journal-drop-cap'] = '2';
      }
      if (element.localName == 'span' &&
          old['data-journal-tab'] == 'true' &&
          element.text == '\t') {
        element.attributes['data-journal-tab'] = 'true';
      }
      final dropCapText = old['data-journal-drop-cap-text'];
      if (element.localName == 'span' &&
          const {'start', 'inline'}.contains(dropCapText)) {
        element.attributes['data-journal-drop-cap-text'] = dropCapText!;
      }
      if (element.localName == 'td' || element.localName == 'th') {
        final hiddenBorders = (old['data-journal-borders'] ?? '')
            .split(' ')
            .where(const {'top', 'right', 'bottom', 'left'}.contains)
            .join(' ');
        if (hiddenBorders.isNotEmpty) {
          element.attributes['data-journal-borders'] = hiddenBorders;
        }
      }
      _restoreDropCapFont(element, old);
      for (final name in ['colspan', 'rowspan', 'colwidth', 'start']) {
        final value = old[name];
        if (value != null && RegExp(r'^\d+(,\d+)*$').hasMatch(value)) {
          element.attributes[name] = value;
        }
      }
      final color = old['data-color'];
      if (color != null &&
          safeCss.hasMatch(color) &&
          !forbiddenCss.hasMatch(color)) {
        element.attributes['data-color'] = color;
      }
      final cleanStyles = <String>[];
      for (final declaration in (old['style'] ?? '').split(';')) {
        final colon = declaration.indexOf(':');
        if (colon < 0) continue;
        final key = declaration.substring(0, colon).trim().toLowerCase();
        final value = declaration.substring(colon + 1).trim();
        if (journalHtmlStyles.contains(key) &&
            safeCss.hasMatch(value) &&
            !forbiddenCss.hasMatch(value)) {
          cleanStyles.add('$key: $value');
        }
      }
      if (const {'table', 'td', 'th'}.contains(element.localName)) {
        if (element.localName == 'table') {
          _restorePagePlacement(element, old, _tableFlows);
          final background = old['data-journal-table-background'];
          if (background == 'solid' || background == 'transparent') {
            element.attributes['data-journal-table-background'] = background!;
          }
          if (old['data-journal-text-box'] == 'true') {
            element.attributes['data-journal-text-box'] = 'true';
            const styleAttribute = 'data-journal-text-box-style';
            final boxStyle = old[styleAttribute];
            if (boxStyle != null && _textBoxStyle.hasMatch(boxStyle)) {
              element.attributes[styleAttribute] = boxStyle;
              final [fill, stroke, width] = boxStyle.split(' ');
              cleanStyles.removeWhere(
                (declaration) => declaration.startsWith('background-color:'),
              );
              final color = fill == 'none' ? 'transparent' : fill;
              cleanStyles.add('background-color: $color');
              if (width != '0')
                cleanStyles.add('border: ${width}px solid $stroke');
            }
          }
          final gap = old['data-journal-gap'];
          if (gap == 'tight' || gap == 'roomy') {
            element.attributes['data-journal-gap'] = gap!;
          }
          if (element.attributes.containsKey('data-journal-anchor') &&
              old['data-journal-keep-paragraphs'] == 'true') {
            element.attributes['data-journal-keep-paragraphs'] = 'true';
          }
        }
        final padding = readJournalCellPadding(
          old[journalCellPaddingAttribute],
        );
        if (padding != null) {
          element.attributes[journalCellPaddingAttribute] =
              old[journalCellPaddingAttribute]!;
          cleanStyles.add(
            '--journal-cell-padding: ${journalCellPaddingLengths(padding)}',
          );
        }
      }
      if (cleanStyles.isNotEmpty) {
        element.attributes['style'] = cleanStyles.join('; ');
      }
    }
    return fragment.outerHtml;
  }
}

const _tableFlows = {
  'square',
  'text-left',
  'text-right',
  'top-bottom',
  'front',
};
final _shape = RegExp(
  r'^(?:square|circle|rectangle|oval|triangle) (?:none|#[0-9a-f]{6})'
  r'(?: #[0-9a-f]{6} (?:[0-9]|1[0-6]) (?:[0-9]|[1-9]\d|[12]\d{2}|3[0-5]\d)'
  r'(?: (?:100|[1-9]?\d) (?:100|[1-9]?\d))?)?$',
);
final _textBoxStyle = RegExp(
  r'^(?:none|#[0-9a-f]{6}) #[0-9a-f]{6} (?:[0-9]|1[0-6])$',
);
final _pageAnchor = RegExp(
  r'^[1-9]\d{0,2}(?: (?:0|[1-9]\d{0,3})(?:\.\d{1,3})?){2}$',
);
final _pageLayer = RegExp(r'^-?[1-9]\d{0,5}$');
final _pageGroup = RegExp(r'^g[1-9]\d{0,8}(?: g[1-9]\d{0,8})*$');

bool _restorePagePlacement(
  dom.Element element,
  Map<Object, String> attributes,
  Set<String> flows,
) {
  final anchor = attributes['data-journal-anchor'];
  if (anchor == null || !_pageAnchor.hasMatch(anchor)) return false;
  element.attributes['data-journal-anchor'] = anchor;
  final flow = attributes['data-journal-flow'];
  if (flows.contains(flow)) {
    element.attributes['data-journal-flow'] = flow!;
  }
  final layer = attributes['data-journal-layer'];
  if (layer != null && _pageLayer.hasMatch(layer)) {
    element.attributes['data-journal-layer'] = layer;
  }
  final group = attributes['data-journal-group'];
  if (group != null && _pageGroup.hasMatch(group)) {
    element.attributes['data-journal-group'] = group;
  }
  return true;
}

void _restoreDropCapFont(dom.Element element, Map<Object, String> attributes) {
  if (!element.attributes.containsKey('data-journal-drop-cap') &&
      !element.attributes.containsKey('data-journal-drop-cap-text'))
    return;
  final font = attributes['data-journal-drop-cap-font'];
  if (const {'Explora', 'Almendra Display'}.contains(font)) {
    element.attributes['data-journal-drop-cap-font'] = font!;
  }
}
