import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Shows a saved version of a Journal page with its formatting, the way
/// Word and Google Docs show an earlier version: headings, bold and italic,
/// lists, tables, alignment and pictures, on a page. It is read-only.
class JournalVersionPage extends StatelessWidget {
  const JournalVersionPage({
    super.key,
    required this.title,
    required this.html,
    this.notice,
  });

  final String title, html;

  /// A note shown above the page, such as why no changes are highlighted.
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyLarge!.copyWith(
      color: theme.colorScheme.onSurface,
      height: 1.45,
    );
    final blocks = _Renderer(
      context,
      base,
    ).blocks(html_parser.parseFragment(html).nodes);
    return _Page(
      children: [
        if (notice case final notice?)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    notice,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (title.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
          ),
        if (blocks.isEmpty)
          Text('This version is empty.', style: theme.textTheme.bodyMedium)
        else
          ...blocks,
      ],
    );
  }
}

/// A page-like sheet that scrolls, used for the version preview.
class _Page extends StatelessWidget {
  const _Page({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final pad = constraints.maxWidth < 480 ? 16.0 : 40.0;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 760),
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: pad),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLowest,
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(4),
              ),
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A page sheet with ready-made content, for the change view.
class JournalVersionSheet extends StatelessWidget {
  const JournalVersionSheet({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _Page(children: children);
}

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
};

class _Renderer {
  _Renderer(this.context, this.base);

  final BuildContext context;
  final TextStyle base;

  ThemeData get theme => Theme.of(context);

  List<Widget> blocks(List<dom.Node> nodes, {TextStyle? style}) {
    final out = <Widget>[];
    final inline = <dom.Node>[];
    void flush() {
      if (inline.isEmpty) return;
      final paragraph = _paragraph(inline, style ?? base, TextAlign.start);
      if (paragraph != null) out.add(paragraph);
      inline.clear();
    }

    for (final node in nodes) {
      if (node is dom.Element && _blockTags.contains(node.localName)) {
        flush();
        out.addAll(_block(node, style ?? base));
      } else if (node is dom.Element &&
          (node.localName == 'style' || node.localName == 'script')) {
        continue;
      } else {
        inline.add(node);
      }
    }
    flush();
    return out;
  }

  TextAlign _align(dom.Element element) {
    final style = element.attributes['style'] ?? '';
    final match = RegExp(r'text-align\s*:\s*(\w+)').firstMatch(style);
    return switch (match?.group(1)) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      'justify' => TextAlign.justify,
      _ => TextAlign.start,
    };
  }

  Widget? _paragraph(List<dom.Node> nodes, TextStyle style, TextAlign align) {
    final spans = [for (final node in nodes) ..._inline(node, style)];
    final text = spans.map((span) => span.toPlainText()).join();
    if (text.trim().isEmpty && !spans.any((span) => span is WidgetSpan)) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(TextSpan(children: spans), textAlign: align),
    );
  }

  List<Widget> _list(dom.Element element, TextStyle style) {
    var number = int.tryParse(element.attributes['start'] ?? '') ?? 1;
    return [
      for (final item in element.children.where(
        (child) => child.localName == 'li',
      ))
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  element.localName == 'ol' ? '${number++}.' : '•',
                  style: style,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: blocks(item.nodes, style: style),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _block(dom.Element element, TextStyle style) {
    final tag = element.localName;
    final textTheme = theme.textTheme;
    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final size = switch (tag) {
          'h1' => textTheme.headlineMedium,
          'h2' => textTheme.headlineSmall,
          'h3' => textTheme.titleLarge,
          _ => textTheme.titleMedium,
        };
        final heading = style
            .merge(size)
            .copyWith(fontWeight: FontWeight.bold, color: style.color);
        final widget = _paragraph(element.nodes, heading, _align(element));
        return [?widget];
      case 'p':
        final widget = _paragraph(element.nodes, style, _align(element));
        return [widget ?? const SizedBox(height: 12)];
      case 'hr':
        return [const Divider(height: 24)];
      case 'blockquote':
        return [
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: theme.dividerColor, width: 3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: blocks(element.nodes, style: style),
            ),
          ),
        ];
      case 'ul' || 'ol':
        return _list(element, style);
      case 'table':
        return [_table(element, style)];
      default:
        return blocks(element.nodes, style: style);
    }
  }

  Widget _table(dom.Element table, TextStyle style) {
    final rows = table.querySelectorAll('tr');
    final width = rows.fold<int>(
      0,
      (most, row) => row.children.length > most ? row.children.length : most,
    );
    if (rows.isEmpty || width == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: theme.dividerColor),
          children: [
            for (final row in rows)
              TableRow(
                children: [
                  for (var i = 0; i < width; i++)
                    i < row.children.length
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              maxWidth: 260,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: blocks(
                                  row.children[i].nodes,
                                  style: row.children[i].localName == 'th'
                                      ? style.copyWith(
                                          fontWeight: FontWeight.bold,
                                        )
                                      : style,
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                ],
              ),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> _inline(dom.Node node, TextStyle style) {
    if (node is dom.Text) {
      final text = node.text.replaceAll(RegExp(r'\s+'), ' ');
      return [TextSpan(text: text, style: style)];
    }
    if (node is! dom.Element) return const [];
    final tag = node.localName;
    if (tag == 'br') return [TextSpan(text: '\n', style: style)];
    if (tag == 'img') return [_picture(node)];
    var next = style;
    switch (tag) {
      case 'b' || 'strong':
        next = style.copyWith(fontWeight: FontWeight.bold);
      case 'i' || 'em':
        next = style.copyWith(fontStyle: FontStyle.italic);
      case 'u':
        next = style.copyWith(decoration: TextDecoration.underline);
      case 's' || 'strike' || 'del':
        next = style.copyWith(decoration: TextDecoration.lineThrough);
      case 'mark':
        next = style.copyWith(
          backgroundColor: theme.colorScheme.tertiaryContainer,
        );
      case 'a':
        next = style.copyWith(
          color: theme.colorScheme.primary,
          decoration: TextDecoration.underline,
        );
      case 'sup' || 'sub':
        next = style.copyWith(fontSize: (style.fontSize ?? 16) * 0.7);
      case 'code':
        next = style.copyWith(fontFamily: 'monospace');
    }
    return [for (final child in node.nodes) ..._inline(child, next)];
  }

  InlineSpan _picture(dom.Element image) {
    final source = image.attributes['src'] ?? '';
    final comma = source.indexOf(',');
    if (source.startsWith('data:image/') &&
        source.contains(';base64,') &&
        comma > 0) {
      try {
        final bytes = base64Decode(source.substring(comma + 1));
        return WidgetSpan(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 360),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _pictureMark(),
            ),
          ),
        );
      } on FormatException {
        // Fall through to the picture mark.
      }
    }
    return WidgetSpan(child: _pictureMark());
  }

  Widget _pictureMark() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(color: theme.dividerColor),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.image_outlined, size: 18, color: base.color),
        const SizedBox(width: 4),
        Text('Picture', style: theme.textTheme.bodySmall),
      ],
    ),
  );
}

const _visibleTags = {
  'p',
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
  'tr',
  'td',
  'th',
  'hr',
  'br',
  'img',
  'b',
  'strong',
  'i',
  'em',
  'u',
  's',
  'strike',
  'del',
  'mark',
  'a',
  'sup',
  'sub',
  'code',
};

const _visibleStyles = {
  'text-align',
  'color',
  'background-color',
  'font-size',
  'font-family',
  'font-weight',
  'font-style',
  'text-decoration',
};

/// What a reader can see on a page: its words and their formatting, with
/// the hidden layout details the writing page records left out. Two
/// versions with the same result look the same.
String journalVisiblePage(String html) {
  final out = StringBuffer();
  void walk(dom.Node node) {
    if (node is dom.Text) {
      out.write(node.text.replaceAll(RegExp(r'\s+'), ' '));
    } else if (node is dom.Element) {
      if (node.localName == 'style' || node.localName == 'script') return;
      final (open, close) = _visibleMarks(node);
      out.write(open);
      node.nodes.forEach(walk);
      out.write(close);
    } else {
      node.nodes.forEach(walk);
    }
  }

  walk(html_parser.parseFragment(html));
  return out.toString().replaceAll(RegExp(r' +'), ' ');
}

/// What is written before and after an element's content: its tag, when
/// it is one a reader sees, and the styles a reader sees.
(String, String) _visibleMarks(dom.Element node) {
  final tag = node.localName;
  final visible = _visibleTags.contains(tag);
  final detail = switch (tag) {
    'img' => ' ${node.attributes['src']}',
    'a' => ' ${node.attributes['href']}',
    _ => '',
  };
  final style = [
    for (final rule in (node.attributes['style'] ?? '').split(';'))
      if (rule.split(':') case [
        final name,
        final value,
      ] when _visibleStyles.contains(name.trim().toLowerCase()))
        '${name.trim().toLowerCase()}:${value.trim()}',
  ]..sort();
  final styles = style.isEmpty ? '' : '{${style.join(';')}}';
  return visible ? ('<$tag$detail$styles>', '</$tag>') : (styles, '');
}
