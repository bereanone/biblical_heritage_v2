import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/database/study_bible_database.dart';
import '../../journal/data/journal_repository.dart';
import '../../journal/presentation/study_location_notes.dart';
import '../data/asv_translation.dart';
import '../data/highlights_repository.dart';
import 'bible_translation_actions.dart';
import 'highlight_render.dart';
import 'viewer_passage_models.dart';
import 'viewer_range_actions_sheet.dart';
import 'viewer_reference_picker.dart';
import 'bible_visible_location_controller.dart';

enum _Edition {
  both('Compare'),
  kjv('KJV'),
  asv('ASV');

  const _Edition(this.label);
  final String label;
}

enum BibleTranslationTool {
  interlinear,
  history,
  library,
  promises,
  adultLesson,
  commentary,
  memory,
  mode,
  tiltScroll,
  tiltSettings,
  autoScroll,
  autoScrollSettings,
}

typedef BibleTranslationTarget = ({
  int blockId,
  bool play,
  BibleTranslationTool? tool,
});

typedef BibleTranslationBottomBarBuilder =
    Widget Function(
      BuildContext context,
      int bookNumber,
      ValueChanged<BibleTranslationTool> openTool,
    );

class BibleTranslationScreen extends StatefulWidget {
  const BibleTranslationScreen({
    super.key,
    required this.location,
    required this.fontScale,
    this.onEditNote,
    this.bottomBarBuilder,
    this.allowPromises = false,
    this.allowPlayback = false,
  });

  final BibleReaderLocation location;
  final double fontScale;
  final Future<void> Function(JournalDocument)? onEditNote;
  final bool allowPromises, allowPlayback;
  final BibleTranslationBottomBarBuilder? bottomBarBuilder;

  @override
  State<BibleTranslationScreen> createState() => _BibleTranslationScreenState();
}

class _BibleTranslationScreenState extends State<BibleTranslationScreen> {
  final _database = StudyBibleDatabase.instance;
  final _positions = ItemPositionsListener.create();
  late var _bookNumber = widget.location.bookNumber;
  late var _bookName = widget.location.bookName;
  late var _chapter = widget.location.chapter;
  late var _verse = widget.location.verse;
  late var _chapterFuture = _loadChapter(_bookNumber, _chapter);
  var _navigationTick = 0;
  late var _asvFuture = AsvTranslation.instance.load();
  var _edition = _Edition.both;
  bool _downloading = false;
  bool _rangeMenuOpen = false;
  Map<String, VerseHighlightRecord> _highlights = {};

  @override
  void initState() {
    super.initState();
    _refreshHighlights();
  }

  Future<void> _refreshHighlights() async {
    final loading = _chapterFuture;
    final number = _chapter;
    final bookName = _bookName;
    try {
      final chapter = await loading;
      if (!mounted || _chapterFuture != loading) return;
      final highlights = await HighlightsRepository()
          .loadHighlightsForVerseRefs([
            for (final verse in chapter.verses)
              '$bookName $number:${verse.number}',
          ]);
      if (!mounted || _chapterFuture != loading) return;
      setState(() => _highlights = highlights);
    } catch (error) {
      debugPrint('Could not load Bible Versions highlights: $error');
    }
  }

  Future<_Chapter> _loadChapter(int book, int chapter) async {
    final (blocks, chapters) = await (
      _database.loadBlocks(bookNumber: book, chapter: chapter),
      _database.loadChapters(book),
    ).wait;
    final rows = blocks.where((row) => (row['block_index'] as int) >= 1);
    final ids = rows.map((row) => row['id'] as int).toList();
    final headings = await _database.loadSectionHeadingsForBlockIds(ids);
    return _Chapter(
      chapters: chapters,
      verses: [
        for (final row in rows)
          (
            id: row['id'] as int,
            number: row['block_index'] as int,
            text: row['plain_text']?.toString() ?? '',
            headings: headings[row['id']] ?? const <String>[],
          ),
      ],
    );
  }

  Future<void> _download() async {
    setState(() => _downloading = true);
    try {
      final edition = await AsvTranslation.instance.download();
      if (!mounted) return;
      final loading = _chapterFuture;
      final chapter = await loading;
      if (!mounted) return;
      if (_chapterFuture == loading) _verse = _visibleVerse(chapter);
      setState(() => _asvFuture = Future.value(edition));
    } catch (error) {
      if (mounted) {
        final detail = error is FormatException ? ' ${error.message}' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not download the ASV.$detail')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  void _changeChapter(int chapter) =>
      _goToPassage(_bookNumber, _bookName, chapter, 1);

  Future<void> _choosePassage(_Chapter chapter) async {
    final selection = await showViewerReferencePicker(
      context,
      initialBookNumber: _bookNumber,
      initialChapter: _chapter,
      initialVerse: _visibleVerse(chapter),
      fontScale: widget.fontScale,
      largerPhoneControls: useLargePhonePassageControls(context),
    );
    if (selection == null || !mounted) return;
    _goToPassage(
      selection.bookNumber,
      selection.bookName,
      selection.chapter,
      selection.verse,
      reload:
          selection.bookNumber != _bookNumber || selection.chapter != _chapter,
    );
  }

  void _goToPassage(
    int bookNumber,
    String bookName,
    int chapter,
    int verse, {
    bool reload = true,
  }) {
    setState(() {
      _bookNumber = bookNumber;
      _bookName = bookName;
      _chapter = chapter;
      _verse = verse;
      _navigationTick++;
      if (reload) {
        _chapterFuture = _loadChapter(bookNumber, chapter);
        _highlights = {};
      }
    });
    if (reload) _refreshHighlights();
  }

  void _openReader(
    int blockId, {
    bool play = false,
    BibleTranslationTool? tool,
  }) {
    Navigator.pop<BibleTranslationTarget>(context, (
      blockId: blockId,
      play: play,
      tool: tool,
    ));
  }

  void _openVisibleTool(_Chapter chapter, BibleTranslationTool tool) {
    final number = _visibleVerse(chapter);
    final verse = chapter.verses.firstWhere((verse) => verse.number == number);
    _openReader(verse.id, tool: tool);
  }

  Future<void> _openRange(
    _Chapter chapter,
    AsvTranslation? asv,
    _Edition edition,
    int anchor,
    String? selected,
  ) async {
    if (_rangeMenuOpen) return;
    _rangeMenuOpen = true;
    final screenContext = context;
    final number = _chapter;
    final book = _bookNumber;
    final bookName = _bookName;
    var start = anchor;
    var end = anchor;
    try {
      while (mounted) {
        final verses = chapter.verses.sublist(start, end + 1);
        final range = BibleTranslationRange(
          bookName: bookName,
          edition: edition.label,
          lines: [
            for (final verse in verses)
              VerseLine(
                blockId: verse.id,
                bookNumber: book,
                chapter: number,
                verse: verse.number,
                html: '',
                text: verse.text,
              ),
          ],
          words: [
            for (final verse in verses)
              selected ??
                  (edition == _Edition.kjv
                          ? verse.text
                          : asv?.verse(book, number, verse.number) ?? '')
                      .trim(),
          ],
        );
        if (!screenContext.mounted) return;
        final action = await range.showActions(
          screenContext,
          fontScale: widget.fontScale,
          allowPromises: widget.allowPromises,
          allowPlayback: widget.allowPlayback,
        );
        if (!mounted ||
            action == null ||
            action == ViewerRangeAction.resetRange) {
          return;
        }
        if (action == ViewerRangeAction.extendRange) {
          final index = await _chooseRangeEnd(chapter, start, end);
          if (!mounted || index == null) return;
          if (index < start) start = index;
          if (index > end) end = index;
          selected = null;
          continue;
        }
        if (action == ViewerRangeAction.playFromHere) {
          _openReader(verses.first.id, play: true);
          return;
        }
        final highlightChanged = await range.apply(
          context,
          action,
          fontScale: widget.fontScale,
          onEditNote: widget.onEditNote,
          onOpenReader: (blockId) async {
            if (mounted && ModalRoute.of(context)?.isCurrent == true) {
              _openReader(blockId);
            }
          },
        );
        if (highlightChanged && mounted) await _refreshHighlights();
        return;
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not complete that range action.'),
          ),
        );
      }
      debugPrint('Bible Versions range action failed: $error');
    } finally {
      _rangeMenuOpen = false;
    }
  }

  Future<int?> _chooseRangeEnd(_Chapter chapter, int start, int end) {
    final eligible = [
      for (var index = 0; index < chapter.verses.length; index++)
        if (index < start || index > end) index,
    ];
    if (eligible.isEmpty) return Future.value(null);
    return showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Extend range to verse'),
        children: [
          for (final index in eligible)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, index),
              child: Text('Verse ${chapter.verses[index].number}'),
            ),
        ],
      ),
    );
  }

  int _visibleVerse(_Chapter chapter) {
    final visible = _positions.itemPositions.value
        .where(
          (position) =>
              position.itemTrailingEdge > 0 &&
              position.index < chapter.verses.length,
        )
        .map((position) => position.index);
    return visible.isEmpty
        ? _verse
        : chapter.verses[visible.reduce((a, b) => a < b ? a : b)].number;
  }

  void _changeEdition(_Edition edition, _Chapter chapter) {
    setState(() {
      _verse = _visibleVerse(chapter);
      _edition = edition;
    });
  }

  @override
  Widget build(BuildContext context) {
    final book = _bookName;
    return Scaffold(
      appBar: AppBar(title: const Text('Bible Versions')),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_Chapter>(
          future: _chapterFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final chapter = snapshot.data;
            if (chapter == null || chapter.verses.isEmpty) {
              return Center(
                child: TextButton(
                  onPressed: () => _changeChapter(_chapter),
                  child: const Text('Could not load the chapter. Try again'),
                ),
              );
            }
            return FutureBuilder<AsvTranslation?>(
              future: _asvFuture,
              builder: (context, edition) {
                final asv = edition.data;
                final view = asv == null ? _Edition.kjv : _edition;
                final index = chapter.chapters.indexOf(_chapter);
                return Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous chapter',
                          onPressed: index <= 0
                              ? null
                              : () =>
                                    _changeChapter(chapter.chapters[index - 1]),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Flexible(
                          child: Tooltip(
                            message: 'Choose book, chapter, and verse',
                            child: TextButton(
                              key: const ValueKey(
                                'bible-versions-reference-picker',
                              ),
                              onPressed: () => _choosePassage(chapter),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      '$book $_chapter:$_verse',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const Icon(Icons.arrow_drop_down),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next chapter',
                          onPressed:
                              index < 0 || index == chapter.chapters.length - 1
                              ? null
                              : () =>
                                    _changeChapter(chapter.chapters[index + 1]),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    if (asv != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SegmentedButton<_Edition>(
                          segments: [
                            for (final option in _Edition.values)
                              ButtonSegment(
                                value: option,
                                label: Text(option.label),
                              ),
                          ],
                          selected: {view},
                          onSelectionChanged: (value) =>
                              _changeEdition(value.single, chapter),
                        ),
                      )
                    else if (_downloading)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Downloading American Standard Version',
                      )
                    else if (edition.connectionState == ConnectionState.done)
                      FilledButton.tonalIcon(
                        onPressed: _download,
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Download ASV (1901)'),
                      ),
                    if (asv != null)
                      Text(
                        'ASV (1901) installed for offline reading',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, limits) {
                          final parallel =
                              view == _Edition.both && limits.maxWidth >= 650;
                          return ScrollablePositionedList.builder(
                            key: ValueKey((_navigationTick, view)),
                            itemPositionsListener: _positions,
                            initialScrollIndex: chapter.verses
                                .indexWhere((verse) => verse.number == _verse)
                                .clamp(0, chapter.verses.length - 1),
                            itemCount: chapter.verses.length,
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemBuilder: (context, index) {
                              final verse = chapter.verses[index];
                              final reference =
                                  '$book $_chapter:${verse.number}';
                              final location = JournalContext.verse(
                                _bookNumber,
                                _chapter,
                                verse.number,
                                reference,
                              );
                              return _VerseComparison(
                                key: ValueKey(verse.id),
                                number: verse.number,
                                headings: verse.headings,
                                kjv: verse.text,
                                asv: asv?.verse(
                                  _bookNumber,
                                  _chapter,
                                  verse.number,
                                ),
                                view: view,
                                parallel: parallel,
                                fontScale: widget.fontScale,
                                onOpenReader: () => _openReader(verse.id),
                                highlight: _highlights[reference],
                                onRange: (edition, text) => _openRange(
                                  chapter,
                                  asv,
                                  edition,
                                  index,
                                  text,
                                ),
                                onNotes: () => showStudyLocationNotes(
                                  context,
                                  location,
                                  onEdit: widget.onEditNote,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    if (widget.bottomBarBuilder case final builder?)
                      builder(
                        context,
                        _bookNumber,
                        (tool) => _openVisibleTool(chapter, tool),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

typedef _Verse = ({int id, int number, String text, List<String> headings});

class _Chapter {
  const _Chapter({required this.chapters, required this.verses});

  final List<int> chapters;
  final List<_Verse> verses;
}

class _VerseComparison extends StatelessWidget {
  const _VerseComparison({
    super.key,
    required this.number,
    required this.headings,
    required this.kjv,
    required this.asv,
    required this.view,
    required this.parallel,
    required this.fontScale,
    required this.onNotes,
    required this.onOpenReader,
    required this.onRange,
    this.highlight,
  });

  final int number;
  final List<String> headings;
  final String kjv;
  final String? asv;
  final _Edition view;
  final bool parallel;
  final double fontScale;
  final VoidCallback onNotes;
  final VoidCallback onOpenReader;
  final void Function(_Edition, String?) onRange;
  final VerseHighlightRecord? highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final render = highlight == null
        ? null
        : resolveHighlightRender(
            highlight!.color,
            theme.brightness == Brightness.dark,
            layerType: HighlightLayerType.savedVerse,
            readerBackground: theme.scaffoldBackgroundColor,
          );
    Widget passage(_Edition edition, String? text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(edition.label, style: theme.textTheme.labelMedium),
              const Spacer(),
              IconButton(
                tooltip: '${edition.label} Range Actions for verse $number',
                icon: const Icon(Icons.more_horiz),
                onPressed: () => onRange(edition, null),
              ),
            ],
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: render?.backgroundColor,
              borderRadius: BorderRadius.circular(4),
            ),
            child: _EditionText(
              text: text,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: render?.textColor,
                fontSize:
                    (theme.textTheme.bodyLarge?.fontSize ?? 16) * fontScale,
              ),
              onRange: (text) => onRange(edition, text),
            ),
          ),
        ],
      ),
    );
    final passages = [
      if (view != _Edition.asv) passage(_Edition.kjv, kjv),
      if (view != _Edition.kjv) passage(_Edition.asv, asv),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Tooltip(
              message: 'Open verse $number in Bible Explorer',
              child: TextButton(
                onPressed: onOpenReader,
                child: Text('$number', style: theme.textTheme.titleSmall),
              ),
            ),
            IconButton(
              tooltip: 'Notes and tags for verse $number',
              icon: const Icon(Icons.edit_note),
              onPressed: onNotes,
            ),
          ],
        ),
        if (view != _Edition.asv)
          for (final heading in headings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                heading,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        if (parallel)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: passages.first),
              const SizedBox(width: 24),
              Expanded(child: passages.last),
            ],
          )
        else
          ...passages,
        const Divider(),
      ],
    );
  }
}

class _EditionText extends StatefulWidget {
  const _EditionText({
    required this.text,
    required this.style,
    required this.onRange,
  });

  final String? text;
  final TextStyle? style;
  final ValueChanged<String?> onRange;

  @override
  State<_EditionText> createState() => _EditionTextState();
}

class _EditionTextState extends State<_EditionText> {
  final _textKey = GlobalKey();
  TextSelection? _selection;
  ({PointerDownEvent event, String text})? _rangeTap;

  String? _selectedText(TextSelection? selection) {
    final text = widget.text;
    if (text == null ||
        selection == null ||
        !selection.isValid ||
        selection.isCollapsed ||
        selection.end > text.length) {
      return null;
    }
    final selected = selection.textInside(text).trim();
    return selected.isEmpty ? null : selected;
  }

  EditableTextState? _editable() {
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

  void _pointerDown(PointerDownEvent event) {
    _rangeTap = null;
    final selected = _selectedText(_selection);
    if (event.buttons != kPrimaryButton || selected == null) return;
    final render = _editable()?.renderEditable;
    if (render == null) return;
    final local = render.globalToLocal(event.position);
    if (render
        .getBoxesForSelection(_selection!)
        .any((box) => box.toRect().contains(local))) {
      _rangeTap = (event: event, text: selected);
    }
  }

  void _pointerUp(PointerUpEvent event) {
    final tap = _rangeTap;
    _rangeTap = null;
    if (tap == null ||
        tap.event.pointer != event.pointer ||
        (event.position - tap.event.position).distance > 8 ||
        event.timeStamp - tap.event.timeStamp >= kLongPressTimeout) {
      return;
    }
    ContextMenuController.removeAny();
    widget.onRange(tap.text);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    if (text == null || text.isEmpty) {
      return Text('No verse text in this edition.', style: widget.style);
    }
    return Listener(
      onPointerDown: _pointerDown,
      onPointerUp: _pointerUp,
      onPointerCancel: (_) => _rangeTap = null,
      child: SelectableText(
        text,
        key: _textKey,
        style: widget.style,
        onSelectionChanged: (value, _) => _selection = value,
        contextMenuBuilder: (context, editable) {
          final selection = editable.currentTextEditingValue.selection;
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: editable.contextMenuAnchors,
            buttonItems: [
              ContextMenuButtonItem(
                label: 'Range Actions',
                onPressed: () {
                  final selected = _selectedText(selection);
                  ContextMenuController.removeAny();
                  editable.hideToolbar();
                  if (selection.isValid) {
                    editable.widget.controller.selection =
                        TextSelection.collapsed(offset: selection.end);
                  }
                  widget.onRange(selected);
                },
              ),
              ...editable.contextMenuButtonItems,
            ],
          );
        },
      ),
    );
  }
}
