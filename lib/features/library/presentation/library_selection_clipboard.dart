import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../reader/presentation/study_export_clipboard.dart';
import '../data/elibrary_markup_repository.dart';
import '../data/library_document_models.dart';
import 'library_book_reader_selection_menu.dart';

/// Character offsets refer to the intact source block, never rendered labels.
class LibraryClipboardPart {
  const LibraryClipboardPart({
    required this.index,
    required this.text,
    required this.start,
    required this.end,
    required this.spans,
  });
  final int index, start, end;
  final String text;
  final List<InlineSpan> spans;
}

LibraryClipboardPart canonicalLibraryClipboardPart(
  LibraryDocumentBlock block,
  int start,
  int end,
) => LibraryClipboardPart(
  index: 0,
  text: block.plainText,
  start: start,
  end: end,
  spans: [
    for (final node in restoreLibraryInlineBoundaryWhitespace(
      plainText: block.plainText,
      nodes: block.formatted.nodes,
    ))
      TextSpan(
        text: node['type'] == 'line_break'
            ? '\n'
            : node['text']?.toString() ?? '',
        style: _nodeStyle(node),
      ),
  ],
);

TextStyle _nodeStyle(Map<String, Object?> node) {
  final marks = (node['marks'] as List<Object?>? ?? const []).toSet();
  return TextStyle(
    fontWeight: marks.contains('bold') ? FontWeight.w700 : null,
    fontStyle: marks.contains('italic') ? FontStyle.italic : null,
    decoration: marks.contains('underline') ? TextDecoration.underline : null,
  );
}

Future<void> copyLibrarySelectionClipboard({
  required LibrarySelectionRangeAction action,
  required String selectedText,
  required String referenceLabel,
  List<LibraryClipboardPart> parts = const [],
  List<LibraryClipboardPart> Function()? buildParts,
  required List<String> sourceBlocks,
  List<ElibraryMarkupRecord>? markups,
}) async {
  final citation =
      action == LibrarySelectionRangeAction.copyWithCitation ||
      action == LibrarySelectionRangeAction.copyWithMarkupAndCitation;
  if (action == LibrarySelectionRangeAction.copyNoCitation ||
      action == LibrarySelectionRangeAction.copyWithCitation) {
    await Clipboard.setData(
      ClipboardData(
        text: buildLibrarySelectionClipboardText(
          selectedText,
          referenceLabel: citation ? referenceLabel : null,
        ),
      ),
    );
    return;
  }
  await copyLibrarySelectionRich(
    selectedText: selectedText,
    parts: buildParts?.call() ?? parts,
    sourceBlocks: sourceBlocks,
    markups: markups ?? const [],
    referenceLabel: citation ? referenceLabel : null,
  );
}

Future<void> copyLibrarySelectionRich({
  required String selectedText,
  required List<LibraryClipboardPart> parts,
  required List<String> sourceBlocks,
  List<ElibraryMarkupRecord> markups = const [],
  String? referenceLabel,
}) async {
  final text = buildLibrarySelectionClipboardText(
    selectedText,
    referenceLabel: referenceLabel,
  );
  if (text.isEmpty) return;
  final valid = markups.where((m) => _matchesSource(m, sourceBlocks)).toList();
  final witness = parts
      .map((p) => p.text.substring(p.start, p.end).trimRight())
      .join('\n\n');
  final html = witness == selectedText.trimRight()
      ? parts.map((p) => '<p>${_partHtml(p, valid)}</p>').join()
      : '<p>${_escape(selectedText.trimRight())}</p>';
  final reference = referenceLabel?.trim() ?? '';
  await copyStudyExport(
    text: text,
    html: '$html${reference.isEmpty ? '' : '<p>— ${_escape(reference)}</p>'}',
  );
}

bool _matchesSource(ElibraryMarkupRecord mark, List<String> blocks) {
  if (mark.deletedAt != null ||
      mark.startBlockIndex < 0 ||
      mark.endBlockIndex < mark.startBlockIndex ||
      mark.endBlockIndex >= blocks.length) {
    return false;
  }
  final selected = <String>[];
  for (var i = mark.startBlockIndex; i <= mark.endBlockIndex; i++) {
    final start = i == mark.startBlockIndex ? mark.startCharOffset : 0;
    final end = i == mark.endBlockIndex ? mark.endCharOffset : blocks[i].length;
    if (start < 0 || end > blocks[i].length || end < start) return false;
    selected.add(blocks[i].substring(start, end).trimRight());
  }
  return selected.join('\n\n') == mark.selectedTextSnapshot;
}

typedef _Run = ({String text, TextStyle style});
List<_Run> _runs(
  List<InlineSpan> spans, [
  TextStyle inherited = const TextStyle(),
]) {
  final result = <_Run>[];
  for (final span in spans.whereType<TextSpan>()) {
    final style = inherited.merge(span.style);
    if (span.text case final text? when text.isNotEmpty) {
      result.add((text: text, style: style));
    }
    result.addAll(_runs(span.children ?? const [], style));
  }
  return result;
}

String _partHtml(LibraryClipboardPart part, List<ElibraryMarkupRecord> marks) {
  var runs = _runs(part.spans);
  if (runs.map((r) => r.text).join() != part.text) {
    runs = [(text: part.text, style: const TextStyle())];
  }
  final selectedEnd = part.text.substring(0, part.end).trimRight().length;
  final result = StringBuffer();
  var offset = 0;
  for (final run in runs) {
    final start = part.start.clamp(offset, offset + run.text.length);
    final end = selectedEnd.clamp(offset, offset + run.text.length);
    if (end > start) {
      result.write(_styledSlices(part, start, end, run.style, marks));
    }
    offset += run.text.length;
  }
  return result.toString();
}

String _styledSlices(
  LibraryClipboardPart part,
  int start,
  int end,
  TextStyle style,
  List<ElibraryMarkupRecord> marks,
) {
  final local = marks
      .where(
        (m) => m.startBlockIndex <= part.index && m.endBlockIndex >= part.index,
      )
      .toList();
  int first(ElibraryMarkupRecord m) =>
      m.startBlockIndex == part.index ? m.startCharOffset : 0;
  int last(ElibraryMarkupRecord m) =>
      m.endBlockIndex == part.index ? m.endCharOffset : part.text.length;
  final cuts = <int>{
    start,
    end,
    for (final m in local) ...[
      first(m).clamp(start, end),
      last(m).clamp(start, end),
    ],
  }.toList()..sort();
  final html = StringBuffer();
  for (var i = 1; i < cuts.length; i++) {
    var applied = style;
    for (final m in local.where(
      (m) => first(m) < cuts[i] && last(m) > cuts[i - 1],
    )) {
      applied = _applyMarkup(applied, m);
    }
    html.write(_styleHtml(part.text.substring(cuts[i - 1], cuts[i]), applied));
  }
  return html.toString();
}

TextStyle _applyMarkup(TextStyle style, ElibraryMarkupRecord mark) {
  if (mark.markupType == ElibraryMarkupRepository.underlineType) {
    return style.copyWith(
      decoration: TextDecoration.combine([
        if (style.decoration != null) style.decoration!,
        TextDecoration.underline,
      ]),
    );
  }
  if (!mark.isHighlight || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(mark.color)) {
    return style;
  }
  return style.copyWith(
    backgroundColor: Color(
      int.parse('FF${mark.color.substring(1)}', radix: 16),
    ),
  );
}

String _escape(String text) =>
    const HtmlEscape().convert(text).replaceAll('\n', '<br>');
String _styleHtml(String text, TextStyle style) {
  var html = _escape(text);
  if ((style.fontWeight?.value ?? 400) >= 600) html = '<b>$html</b>';
  if (style.fontStyle == FontStyle.italic) html = '<i>$html</i>';
  if (style.decoration?.contains(TextDecoration.underline) == true) {
    html = '<u>$html</u>';
  }
  if (style.decoration?.contains(TextDecoration.lineThrough) == true) {
    html = '<s>$html</s>';
  }
  final color = style.backgroundColor;
  if (color != null) {
    html =
        '<span style="background-color:#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}">$html</span>';
  }
  return html;
}
