import '../data/library_bible_book_aliases.dart';
import '../../reader/presentation/bible_explorer_screen.dart';
import '../../reader/presentation/bible_visible_location_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../../../core/database/study_bible_database.dart';
import '../../reader/data/commentary_reference_parser.dart';
import '../../reader/data/highlights_repository.dart';
import '../../reader/presentation/highlight_popup.dart';
import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../../reader/presentation/viewer_markup_span_builder.dart';
import 'library_book_reader_selection_menu.dart';

class LibraryVerseTarget {
  const LibraryVerseTarget(this.book, this.chapter, this.verse);
  final int book;
  final int chapter;
  final int verse;
}

String _expandedLibraryBook(String book) => expandedLibraryBibleBook(book);

/// Fail closed on qualifiers/unknown syntax, never silently omit a verse suffix.
List<LibraryVerseTarget> parseLibraryCitation(
  String citation,
  List<BookRecord> books,
) {
  var text = citation.trim();
  if (text.startsWith('(') && text.endsWith(')')) {
    text = text.substring(1, text.length - 1);
  }
  final lookup = BibleReferenceParser.buildBookLookup(books);
  final aliases = BibleReferenceParser.buildBookAliases(books);
  final result = <LibraryVerseTarget>[];
  String? previousBook;
  for (final part in text.split(';')) {
    final match = RegExp(
      r'^\s*(?:(.+?)\s+)?(\d+)\s*:\s*([\d,\s–-]+)\.?\s*$',
    ).firstMatch(part);
    if (match == null) throw const FormatException('Citation needs review');
    final book = match.group(1)?.trim() ?? previousBook;
    if (book == null) throw const FormatException('Book name missing');
    previousBook = book;
    final chapter = int.parse(match.group(2)!);
    final probe = '${_expandedLibraryBook(book)} $chapter:1';
    final parsed = BibleReferenceParser.extractReferences(
      probe,
      lookup,
      aliases: aliases,
    );
    if (parsed.length != 1 ||
        parsed.single.originalReferenceText.toLowerCase() !=
            probe.toLowerCase()) {
      throw const FormatException('Book name not recognized');
    }
    for (final range in match.group(3)!.split(',')) {
      final span = RegExp(
        r'^\s*(\d+)\s*(?:[-–]\s*(\d+))?\s*$',
      ).firstMatch(range);
      if (span == null) throw const FormatException('Verse range needs review');
      final first = int.parse(span.group(1)!);
      final last = int.parse(span.group(2) ?? span.group(1)!);
      if (chapter < 1 || first < 1 || last < first || last - first > 200) {
        throw const FormatException('Invalid verse range');
      }
      for (var verse = first; verse <= last; verse++) {
        if (result.length >= 200) {
          throw const FormatException('Citation too long');
        }
        if (!result.any(
          (v) =>
              v.book == parsed.single.bookId &&
              v.chapter == chapter &&
              v.verse == verse,
        )) {
          result.add(LibraryVerseTarget(parsed.single.bookId, chapter, verse));
        }
      }
    }
  }
  return result;
}

/// Mirrors [loadLibraryPopupVerses]'s resolution rules synchronously against
/// a preloaded verse-count table (bookNumber -> chapter -> highest verse), so
/// the reader can decide whether to underline a detected reference without a
/// database round trip per candidate. Any syntax or bound this rejects is
/// exactly what the popup itself would reject or fail to find text for.
bool libraryCitationResolves(
  String book,
  String locator,
  List<BookRecord> books,
  Map<int, Map<int, int>> verseCounts,
) {
  try {
    if (locator.contains(':')) {
      final targets = parseLibraryCitation('$book $locator', books);
      if (targets.isEmpty) return false;
      return targets.every((target) {
        final maxVerse = verseCounts[target.book]?[target.chapter];
        return maxVerse != null &&
            target.verse >= 1 &&
            target.verse <= maxVerse;
      });
    }
    // Bare number(s) with no colon: either chapter number(s) in a
    // multi-chapter book, or verse number(s) in a single-chapter book
    // (Obadiah, Jude). Reuse the chapter-1 probe purely to resolve the book
    // and split the number list, exactly as loadLibraryPopupVerses does.
    final probe = parseLibraryCitation('$book 1:$locator', books);
    if (probe.isEmpty) return false;
    final chapters = verseCounts[probe.first.book];
    if (chapters == null || chapters.isEmpty) return false;
    if (chapters.length == 1) {
      final maxVerse = chapters.values.single;
      return probe.every((t) => t.verse >= 1 && t.verse <= maxVerse);
    }
    return probe.every((t) => chapters.containsKey(t.verse));
  } on FormatException {
    return false;
  }
}

class LibraryPopupVerse {
  const LibraryPopupVerse(
    this.target,
    this.label,
    this.html, {
    this.blockId,
    this.startsInRedLetter = false,
  });
  final LibraryVerseTarget target;
  final String label;
  final String html;
  final int? blockId;
  final bool startsInRedLetter;

  InlineSpan buildSpan({
    required TextStyle baseStyle,
    required Color redLetterColor,
    bool isNightMode = false,
  }) => buildViewerMarkupSpan(
    html: html,
    fallbackText: '',
    baseStyle: baseStyle,
    redLetterColor: redLetterColor,
    isNightMode: isNightMode,
    startsInRedLetter: startsInRedLetter,
    blockId: blockId,
  );
}

Future<List<LibraryPopupVerse>> loadLibraryPopupVerses(String citation) async {
  final db = StudyBibleDatabase.instance;
  final books = await db.loadBooks();
  var lookup = citation.trim();
  if (lookup.startsWith('(') && lookup.endsWith(')')) {
    lookup = lookup.substring(1, lookup.length - 1).trim();
  }
  final chapterOnly = lookup.contains(':')
      ? null
      : RegExp(r'^(.+?)\s+(\d+(?:\s*[-–,]\s*\d+)*)\.?$').firstMatch(lookup);
  if (chapterOnly != null) {
    final book = chapterOnly[1]!;
    final numbers = chapterOnly[2]!;
    final probe = parseLibraryCitation('$book 1:$numbers', books);
    final bookId = probe.first.book;
    final chapters = await db.loadChapters(bookId);
    if (chapters.length == 1) {
      // Obadiah 15,16 and Jude 14 are verse references in one-chapter books.
      lookup = '$book ${chapters.single}:$numbers';
    } else {
      final expanded = <String>[];
      var count = 0;
      for (final requested in probe) {
        final chapter = requested.verse;
        if (!chapters.contains(chapter)) {
          throw const FormatException('Chapter unavailable');
        }
        final verses = await db.loadVerses(
          bookNumber: bookId,
          chapter: chapter,
        );
        count += verses.length;
        if (verses.isEmpty || count > 200) {
          throw const FormatException('Chapter range unavailable or too long');
        }
        expanded.add('$book $chapter:${verses.join(',')}');
      }
      lookup = expanded.join('; ');
    }
  }
  final targets = parseLibraryCitation(lookup, books);
  final throughChapterByBook = <int, int>{};
  for (final target in targets) {
    final previous = throughChapterByBook[target.book] ?? 0;
    if (target.chapter > previous) {
      throughChapterByBook[target.book] = target.chapter;
    }
  }
  final blocks = <(int, int, int), LibraryPopupVerse>{};
  for (final entry in throughChapterByBook.entries) {
    final rows = await db.loadVerseBlocks(
      bookNumber: entry.key,
      throughChapter: entry.value,
    );
    final name = books.firstWhere((b) => b.bookNumber == entry.key).bookName;
    var inRedLetter = false;
    for (final row in rows) {
      final chapter = (row['chapter'] as num).toInt();
      final verse = (row['block_index'] as num).toInt();
      final html = row['html']?.toString() ?? '';
      final key = (entry.key, chapter, verse);
      if (blocks.containsKey(key)) {
        throw const FormatException('Ambiguous Bible verse block');
      }
      blocks[key] = LibraryPopupVerse(
        LibraryVerseTarget(entry.key, chapter, verse),
        '$name $chapter:$verse',
        html,
        blockId: (row['id'] as num).toInt(),
        startsInRedLetter: inRedLetter,
      );
      inRedLetter = computeViewerRedLetterContinuation(
        html,
        startsInRedLetter: inRedLetter,
      );
    }
  }
  final verses = <LibraryPopupVerse>[];
  for (final target in targets) {
    final block = blocks[(target.book, target.chapter, target.verse)];
    if (block == null ||
        block.html.trim().isEmpty ||
        block
            .buildSpan(baseStyle: const TextStyle(), redLetterColor: Colors.red)
            .toPlainText()
            .trim()
            .isEmpty) {
      throw const FormatException('Verse block unavailable in this Bible');
    }
    verses.add(block);
  }
  return verses;
}

Future<List<LibraryPopupVerse>> loadLibraryPopupContext(
  List<LibraryPopupVerse> selected, {
  int radius = 2,
}) async {
  if (selected.isEmpty) return const <LibraryPopupVerse>[];
  final db = StudyBibleDatabase.instance;
  final books = await db.loadBooks();
  final verseCounts = await db.loadVerseCounts();
  final grouped = <(int, int), List<int>>{};
  for (final verse in selected) {
    grouped
        .putIfAbsent((verse.target.book, verse.target.chapter), () => <int>[])
        .add(verse.target.verse);
  }
  final result = <LibraryPopupVerse>[];
  for (final entry in grouped.entries) {
    final book = books.firstWhere((item) => item.bookNumber == entry.key.$1);
    final maxVerse = verseCounts[entry.key.$1]?[entry.key.$2];
    if (maxVerse == null) continue;
    entry.value.sort();
    final first = (entry.value.first - radius).clamp(1, maxVerse);
    final last = (entry.value.last + radius).clamp(1, maxVerse);
    result.addAll(
      await loadLibraryPopupVerses(
        '${book.bookName} ${entry.key.$2}:$first-$last',
      ),
    );
  }
  return result;
}

Future<String> tagLibraryPopupVerses(List<LibraryPopupVerse> verses) async {
  final repository = HashTagRepository();
  final tag = repository.normalizeTagName(
    await repository.loadDefaultTag() ?? '',
  );
  if (tag.isEmpty) return 'No default hashtag currently selected.';
  final category = await repository.loadDefaultTagCategory();
  var inserted = 0;
  var skipped = 0;
  for (final verse in verses) {
    final target = verse.target;
    final result = await repository.addBibleRangeToTag(
      tag: tag,
      bookNumber: target.book,
      chapter: target.chapter,
      verseStart: target.verse,
      verseEnd: target.verse,
      category: category,
    );
    inserted += result.inserted;
    skipped += result.skipped;
  }
  return inserted > 0
      ? 'Added $inserted verse(s) to $tag.'
      : skipped == verses.length
      ? 'These verses are already in $tag.'
      : 'No verses were added. Please check the active hashtag.';
}

Future<void> showBookBibleCitation(
  BuildContext context,
  String citation,
  double fontScale,
) => showLibraryVersePopup(
  context,
  citation,
  fontScale,
  onOpenBibleVerse: (verse) async {
    final blockId = verse.blockId;
    if (blockId == null) return;
    await BibleExplorerScreen.openCitedVerse(
      context,
      BibleVisibleLocation(
        blockId: blockId,
        bookNumber: verse.target.book,
        chapter: verse.target.chapter,
        verse: verse.target.verse,
      ),
      returnLabel: 'Back to book',
    );
  },
);

Future<void> showLibraryVersePopup(
  BuildContext context,
  String citation,
  double fontScale, {
  String? archivedText,
  Future<void> Function(LibraryPopupVerse)? onOpenBibleVerse,
  bool openCitedVerseOnTap = false,
}) async {
  final verse = await showDialog<LibraryPopupVerse>(
    context: context,
    builder: (dialogContext) => LibraryVersePopup(
      citation: citation,
      fontScale: fontScale,
      archivedText: archivedText,
      openCitedVerseOnTap: openCitedVerseOnTap,
      onOpenBibleVerse: onOpenBibleVerse == null
          ? null
          : (verse) => Navigator.of(dialogContext).pop(verse),
    ),
  );
  if (context.mounted && verse != null) await onOpenBibleVerse?.call(verse);
}

class LibraryVersePopup extends StatefulWidget {
  const LibraryVersePopup({
    super.key,
    required this.citation,
    this.fontScale = 1,
    this.archivedText,
    this.loader = loadLibraryPopupVerses,
    this.contextLoader = loadLibraryPopupContext,
    this.tagger = tagLibraryPopupVerses,
    this.onOpenBibleVerse,
    this.openCitedVerseOnTap = false,
  });
  final String citation;
  final double fontScale;
  final String? archivedText;
  final Future<List<LibraryPopupVerse>> Function(String) loader;
  final Future<List<LibraryPopupVerse>> Function(List<LibraryPopupVerse>)
  contextLoader;
  final Future<String> Function(List<LibraryPopupVerse>) tagger;
  final ValueChanged<LibraryPopupVerse>? onOpenBibleVerse;
  final bool openCitedVerseOnTap; // Cited verses open without context view.
  @override
  State<LibraryVersePopup> createState() => _LibraryVersePopupState();
}

typedef _PopupVerseLayout = ({
  LibraryPopupVerse verse,
  int offset,
  int end,
  List<ViewerMarkupSegment> segments,
});

class _LibraryVersePopupState extends State<LibraryVersePopup> {
  late final Future<List<LibraryPopupVerse>> _verses = widget.loader(
    widget.citation,
  );
  bool _busy = false, _contextBusy = false;
  bool _showContext = false;
  List<LibraryPopupVerse>? _contextVerses;
  String? _message;
  final _textKey = GlobalKey();
  TextSelection? _selection;
  ({int pointer, Offset position, TextSelection selection})? _selectionTap;
  ({PointerDownEvent event, LibraryPopupVerse verse})? _contextTap;
  bool _menuOpen = false;
  final _highlights = <String, List<VerseHighlightRecord>>{};
  final _verseLinks = <int, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final link in _verseLinks.values) {
      link.dispose();
    }
    super.dispose();
  }

  EditableTextState? get _editable {
    EditableTextState? result;
    void visit(Element element) {
      if (element is StatefulElement && element.state is EditableTextState) {
        result = element.state as EditableTextState;
      } else {
        element.visitChildren(visit);
      }
    }

    _textKey.currentContext?.visitChildElements(visit);
    return result;
  }

  void _selectionDown(PointerDownEvent event) {
    final selection = _selection;
    final editable = _editable?.renderEditable;
    if (event.buttons != kPrimaryButton ||
        editable == null ||
        selection == null ||
        selection.isCollapsed ||
        !selection.isValid) {
      return;
    }
    final local = editable.globalToLocal(event.position);
    if (editable
        .getBoxesForSelection(selection)
        .any((box) => box.toRect().contains(local))) {
      _selectionTap = (
        pointer: event.pointer,
        position: event.position,
        selection: selection,
      );
    }
  }

  Future<void> _openRange(
    TextSelection selection,
    String text,
    List<_PopupVerseLayout> passages,
  ) async {
    if (_menuOpen ||
        !selection.isValid ||
        selection.isCollapsed ||
        selection.end > text.length) {
      return;
    }
    final selected = selection.textInside(text).trim();
    if (selected.isEmpty) return;
    _menuOpen = true;
    final verses = <LibraryPopupVerse>[];
    final highlights = <TokenHighlightSelection>[];
    for (final passage in passages) {
      var offset = passage.offset;
      final words = <ViewerMarkupSegment>[];
      for (final segment in passage.segments) {
        final end = offset + segment.text.length;
        if (selection.start < end &&
            selection.end > offset &&
            segment.wordIndex != null) {
          words.add(segment);
        }
        offset = end;
      }
      if (words.isEmpty) continue;
      verses.add(passage.verse);
      if (passage.verse.blockId == null) continue;
      final tokens = words.map((word) => word.tokenIndex).whereType<int>();
      highlights.add(
        TokenHighlightSelection(
          verseRef: passage.verse.label,
          startWord: words.first.wordIndex,
          endWord: words.last.wordIndex,
          startToken: tokens.firstOrNull ?? 1,
          endToken: tokens.lastOrNull ?? 1,
        ),
      );
    }
    final reference = switch (verses.length) {
      0 => widget.citation,
      1 => verses.first.label,
      _
          when verses.first.target.book == verses.last.target.book &&
              verses.first.target.chapter == verses.last.target.chapter =>
        '${verses.first.label}–${verses.last.target.verse}',
      _ => verses.map((verse) => verse.label).join('; '),
    };
    ContextMenuController.removeAny();
    _updateSelection(selection);
    try {
      final choice = await showLibrarySelectionRangeActionsSheet(
        context,
        payload: LibrarySelectionRangeActionsPayload(
          referenceLabel: '$reference · KJV',
          previewText: selected,
          enableClearMarkup: false,
        ),
        fontScale: widget.fontScale,
        showPlayFromHere: false,
        showRichCopy: false,
        showBookMarkup: false,
        showBibleHighlight: highlights.isNotEmpty,
        onTagVerses: verses.isEmpty ? null : () => _tag(verses),
      );
      if (!mounted) return;
      switch (choice) {
        case LibrarySelectionRangeAction.copyNoCitation:
        case LibrarySelectionRangeAction.copyWithCitation:
          await Clipboard.setData(
            ClipboardData(
              text: choice == LibrarySelectionRangeAction.copyWithCitation
                  ? '$selected\n\n$reference (KJV)'
                  : selected,
            ),
          );
          break;
        case LibrarySelectionRangeAction.highlight:
          final refs = highlights.map((range) => range.verseRef).toList();
          final changed = await showHighlightPopup(
            context,
            verseRefs: refs,
            tokenSelections: highlights,
          );
          if (changed == true && mounted) await _refreshHighlights(verses);
          break;
        case LibrarySelectionRangeAction.resetRange:
          _updateSelection(TextSelection.collapsed(offset: selection.start));
          break;
        default:
          break;
      }
    } finally {
      _menuOpen = false;
    }
  }

  void _updateSelection(TextSelection selection) {
    final editable = _editable;
    if (editable == null) return;
    editable.userUpdateTextEditingValue(
      editable.currentTextEditingValue.copyWith(selection: selection),
      SelectionChangedCause.tap,
    );
  }

  Future<void> _refreshHighlights(List<LibraryPopupVerse> verses) async {
    final refs = verses
        .where((verse) => verse.blockId != null)
        .map((verse) => verse.label)
        .toList();
    if (refs.isEmpty) return;
    try {
      final records = await HighlightsRepository()
          .loadHighlightRangesForVerseRefs(refs);
      if (mounted) {
        setState(() {
          for (final ref in refs) {
            _highlights[ref] = records[ref] ?? const [];
          }
        });
      }
    } catch (_) {
      // Passage reading and copying remain available while markup is unavailable.
    }
  }

  bool get _tapOpens => _showContext || widget.openCitedVerseOnTap;
  void _openContextVerse(LibraryPopupVerse verse) {
    if (!_tapOpens ||
        _menuOpen ||
        _selectionTap != null ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    widget.onOpenBibleVerse?.call(verse);
  }

  LibraryPopupVerse? _verseAt(Offset point, List<_PopupVerseLayout> passages) {
    final editable = _editable?.renderEditable;
    if (editable == null) return null;
    final offset = editable.getPositionForPoint(point).offset;
    final local = editable.globalToLocal(point);
    for (final passage in passages) {
      if (passage.verse.blockId == null ||
          offset < passage.offset ||
          offset > passage.end) {
        continue;
      }
      final selection = TextSelection(
        baseOffset: passage.offset,
        extentOffset: passage.end,
      );
      if (editable
          .getBoxesForSelection(selection)
          .any((box) => box.toRect().contains(local))) {
        return passage.verse;
      }
    }
    return null;
  }

  Widget _reading(List<LibraryPopupVerse> verses, {String? archivedText}) {
    final theme = Theme.of(context);
    final night = theme.brightness == Brightness.dark;
    final red = night ? const Color(0xFFFF3B30) : const Color(0xFFC62828);
    final style = TextStyle(
      fontSize: 18 * widget.fontScale,
      color: theme.colorScheme.onSurface,
    );
    final canOpenVerse = _tapOpens && widget.onOpenBibleVerse != null;
    final passages = <_PopupVerseLayout>[];
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final verse in verses) {
      final heading = '${spans.isEmpty ? '' : '\n\n'}${verse.label}\n';
      final segments = parseViewerMarkupSegments(
        html: verse.html,
        fallbackText: '',
        baseStyle: style,
        redLetterColor: red,
        startsInRedLetter: verse.startsInRedLetter,
        splitWords: true,
      );
      final span = buildViewerMarkupSpan(
        html: verse.html,
        fallbackText: '',
        baseStyle: style,
        redLetterColor: red,
        startsInRedLetter: verse.startsInRedLetter,
        isNightMode: night,
        blockId: verse.blockId,
        persistedHighlights: _highlights[verse.label] ?? const [],
      );
      final blockId = verse.blockId;
      final link = canOpenVerse && blockId != null
          ? _verseLinks.putIfAbsent(blockId, TapGestureRecognizer.new)
          : null;
      link?.onTap = () => _openContextVerse(verse);
      spans.addAll([
        TextSpan(
          text: heading,
          recognizer: link,
          style: link == null
              ? null
              : TextStyle(
                  color: theme.colorScheme.primary,
                  decoration: TextDecoration.underline,
                ),
        ),
        span,
      ]);
      offset += heading.length;
      final end = offset + span.toPlainText().length;
      passages.add((
        verse: verse,
        offset: offset,
        end: end,
        segments: segments,
      ));
      offset = end;
    }
    final passage = TextSpan(text: archivedText, children: spans);
    final text = passage.toPlainText();
    void range(TextSelection selection) =>
        _openRange(selection, text, passages);
    return SingleChildScrollView(
      key: const ValueKey('library-popup-verses'),
      child: Listener(
        onPointerDown: (event) {
          _selectionDown(event);
          if (canOpenVerse &&
              _selectionTap == null &&
              event.buttons == kPrimaryButton) {
            final verse = _verseAt(event.position, passages);
            if (verse != null) _contextTap = (event: event, verse: verse);
          }
        },
        onPointerMove: (event) {
          final tap = _contextTap;
          if (tap != null &&
              tap.event.pointer == event.pointer &&
              (event.position - tap.event.position).distance > 8) {
            _contextTap = null;
          }
        },
        onPointerCancel: (_) {
          _selectionTap = null;
          _contextTap = null;
        },
        onPointerUp: (event) {
          final tap = _selectionTap;
          final contextTap = _contextTap;
          _selectionTap = null;
          _contextTap = null;
          if (tap != null &&
              tap.pointer == event.pointer &&
              (event.position - tap.position).distance <= 8) {
            range(tap.selection);
          } else if (contextTap != null &&
              contextTap.event.pointer == event.pointer &&
              (event.position - contextTap.event.position).distance <= 8 &&
              event.timeStamp - contextTap.event.timeStamp <
                  kLongPressTimeout) {
            _openContextVerse(contextTap.verse);
          }
        },
        child: SelectableText.rich(
          passage,
          key: _textKey,
          style: style,
          onSelectionChanged: (selection, _) => _selection = selection,
          contextMenuBuilder: (context, editable) {
            final selection = editable.currentTextEditingValue.selection;
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editable.contextMenuAnchors,
              buttonItems: [
                if (selection.isValid && !selection.isCollapsed)
                  ContextMenuButtonItem(
                    label: 'Range Actions',
                    onPressed: () => range(selection),
                  ),
                ...editable.contextMenuButtonItems,
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _toggleContext(List<LibraryPopupVerse> selected) async {
    if (_contextBusy) return;
    if (_showContext) {
      setState(() => _showContext = false);
      return;
    }
    if (_contextVerses != null) {
      setState(() => _showContext = true);
      return;
    }
    setState(() => _contextBusy = true);
    try {
      final verses = await widget.contextLoader(selected);
      if (mounted) {
        setState(() {
          _contextVerses = verses;
          _showContext = true;
        });
        await _refreshHighlights(verses);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Surrounding Bible context is unavailable.');
      }
    } finally {
      if (mounted) setState(() => _contextBusy = false);
    }
  }

  Future<void> _tag(List<LibraryPopupVerse> verses) async {
    if (_busy || verses.isEmpty) return;
    setState(() => _busy = true);
    try {
      final message = await widget.tagger(verses);
      if (mounted) setState(() => _message = message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Tagging did not finish. Please check your hashtag before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LibraryPopupVerse>>(
    future: _verses,
    builder: (context, snapshot) {
      final verses = snapshot.data ?? const <LibraryPopupVerse>[];
      final narrow =
          MediaQuery.sizeOf(context).width < 620 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final back = IconButton(
        tooltip: 'Close verse popup',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).pop(),
      );
      final action = snapshot.hasData && !snapshot.hasError && verses.isNotEmpty
          ? Tooltip(
              message: 'Add to active hashtag',
              child: ElevatedButton.icon(
                icon: const Text('!'),
                label: const Text('Add to default hashtag'),
                onPressed: _busy ? null : () => _tag(verses),
              ),
            )
          : null;
      final contextAction =
          snapshot.hasData && !snapshot.hasError && verses.isNotEmpty
          ? TextButton.icon(
              icon: Icon(
                _showContext ? Icons.menu_book : Icons.chrome_reader_mode,
              ),
              label: Text(
                _showContext ? 'Show cited verses' : 'Show Bible context',
              ),
              onPressed: _contextBusy ? null : () => _toggleContext(verses),
            )
          : null;
      final openVerse = verses.where((v) => v.blockId != null).firstOrNull;
      final openInBible = widget.onOpenBibleVerse != null && openVerse != null
          ? TextButton.icon(
              onPressed: () => widget.onOpenBibleVerse?.call(openVerse),
              icon: const Icon(Icons.menu_book),
              label: const Text('Open in Bible'),
            )
          : null;
      final displayedVerses = _showContext ? _contextVerses ?? verses : verses;
      return AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                back,
                Expanded(
                  child: Text(widget.citation, textAlign: TextAlign.center),
                ),
                if (!narrow && action != null)
                  action
                else
                  const SizedBox(width: 48),
              ],
            ),
            if (narrow && action != null)
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [?contextAction, action],
              )
            else if (contextAction != null)
              Align(alignment: Alignment.centerRight, child: contextAction),
            if (openInBible != null)
              Align(alignment: Alignment.centerRight, child: openInBible),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _message!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
            if (_message == 'No default hashtag currently selected.')
              Text(
                'Select a default hashtag in the Bible reader.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: verses.isEmpty && widget.archivedText?.isNotEmpty == true
              ? _reading(const [], archivedText: widget.archivedText)
              : snapshot.hasError
              ? const Text(
                  'This Bible reference could not be fully resolved in the installed Bible.',
                )
              : !snapshot.hasData
              ? const SizedBox(
                  height: 64,
                  child: Center(child: CircularProgressIndicator()),
                )
              : _reading(displayedVerses),
        ),
      );
    },
  );
}
