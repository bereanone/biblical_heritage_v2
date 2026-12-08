import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../library/data/library_bible_book_aliases.dart';
import '../../library/data/library_citation_parser.dart';
import 'promises_audio.dart';

class PromisePrayerCitation {
  const PromisePrayerCitation(this.start, this.end, this.reference);
  final int start;
  final int end;
  final String reference;
}

/// Keep the original prayer intact, including an inherited book name in
/// references such as "Ps. 136:23; 138:7", but give each passage its own link.
List<PromisePrayerCitation> promisePrayerCitations(String text) {
  final result = <PromisePrayerCitation>[];
  for (final match in findLibraryCitations(text)) {
    final book = expandedLibraryBibleBook(match.book);
    final locatorStart = text.indexOf(match.locator, match.start);
    if (locatorStart < match.start || locatorStart >= match.end) continue;
    var cursor = locatorStart;
    var first = true;
    for (final part in match.locator.split(';')) {
      final trimmed = part.trim();
      final leading = part.length - part.trimLeft().length;
      final start = first ? match.start : cursor + leading;
      final end = cursor + part.trimRight().length;
      var locator = trimmed;
      if (!locator.contains(':')) {
        if (const {
          'Obadiah',
          'Philemon',
          '2 John',
          '3 John',
          'Jude',
        }.contains(book)) {
          locator = '1:$locator';
        } else {
          // A whole-chapter citation opens at its first verse.
          final chapter = RegExp(r'^\d+').firstMatch(locator)?.group(0);
          if (chapter != null) locator = '$chapter:1';
        }
      }
      final reference = '$book $locator';
      try {
        parsePromiseReference(reference);
        result.add(PromisePrayerCitation(start, end, reference));
      } on FormatException {
        // Unresolved source wording remains ordinary selectable text.
      }
      cursor += part.length + 1;
      first = false;
    }
  }
  return result;
}

class PromisePrayerText extends StatefulWidget {
  const PromisePrayerText({
    super.key,
    required this.text,
    this.style,
    this.onCitation,
  });
  final String text;
  final TextStyle? style;
  final ValueChanged<String>? onCitation;

  @override
  State<PromisePrayerText> createState() => _PromisePrayerTextState();
}

class _PromisePrayerTextState extends State<PromisePrayerText> {
  List<PromisePrayerCitation> _citations = [];
  final _recognizers = <TapGestureRecognizer>[];
  bool _hasSelection = false;

  void _updateCitations() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    _citations = promisePrayerCitations(widget.text);
    for (final citation in _citations) {
      _recognizers.add(
        TapGestureRecognizer()
          ..onTap = () {
            if (!_hasSelection) widget.onCitation?.call(citation.reference);
          },
      );
    }
    _hasSelection = false;
  }

  @override
  void initState() {
    super.initState();
    _updateCitations();
  }

  @override
  void didUpdateWidget(covariant PromisePrayerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _updateCitations();
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (var i = 0; i < _citations.length; i++) {
      final citation = _citations[i];
      spans.add(TextSpan(text: widget.text.substring(cursor, citation.start)));
      spans.add(
        TextSpan(
          text: widget.text.substring(citation.start, citation.end),
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: _recognizers[i],
          mouseCursor: SystemMouseCursors.click,
        ),
      );
      cursor = citation.end;
    }
    spans.add(TextSpan(text: widget.text.substring(cursor)));
    return SelectableText.rich(
      TextSpan(style: widget.style, children: spans),
      onSelectionChanged: (selection, _) =>
          _hasSelection = !selection.isCollapsed,
    );
  }
}
