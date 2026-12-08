import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../../core/database/study_bible_database.dart' show BookRecord;
import '../../dictionary/data/webster_dictionary.dart';
import '../../dictionary/presentation/webster_dictionary_dialog.dart';
import '../../library/presentation/library_book_reader_selection_menu.dart';
import '../../library/presentation/library_verse_popup.dart';
import '../../reader/presentation/bible_explorer_screen.dart';
import '../../reader/presentation/bible_visible_location_controller.dart';
import '../../sabbath_school/data/adult_lesson_repository.dart';
import '../data/journal_lesson_repository.dart';
import '../data/journal_repository.dart';
import 'journal_lesson_annotation_widgets.dart';
import 'journal_lesson_citation.dart';
import 'journal_lesson_navigation.dart';

Future<void> _openLessonVerse(
  BuildContext context,
  LibraryPopupVerse verse,
) async {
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
    returnLabel: 'Back to Sabbath School',
  );
}

Future<void> _showLessonCitation(
  BuildContext context,
  String reference, {
  String? archivedText,
  double textScale = 1,
}) => showLibraryVersePopup(
  context,
  lessonPopupCitation(reference),
  textScale,
  archivedText: archivedText,
  openCitedVerseOnTap: true,
  onOpenBibleVerse: (verse) => _openLessonVerse(context, verse),
);

class JournalLessonSource extends StatefulWidget {
  const JournalLessonSource({
    super.key,
    required this.date,
    required this.onDateChanged,
    required this.onNotes,
    required this.onLink,
    required this.linked,
    this.textScale = 1,
    this.onTextScaleChanged,
    this.repository,
    this.documentId,
    this.onAnnotationSaved,
  });

  final DateTime date;
  final ValueChanged<DateTime> onDateChanged;
  final VoidCallback onNotes;
  final VoidCallback onLink;
  final bool linked;
  final double textScale;
  final ValueChanged<double>? onTextScaleChanged;
  final JournalLessonRepository? repository;
  final String? documentId;
  final Future<void> Function(String)? onAnnotationSaved;

  @override
  State<JournalLessonSource> createState() => _JournalLessonSourceState();
}

class _JournalLessonSourceState extends State<JournalLessonSource> {
  late Future<JournalLesson> reading = _read();
  late final savedReferences = AdultLessonRepository.instance.saved(
    widget.date,
  );
  late final nextQuarter = widget.repository == null
      ? AdultLessonRepository.instance.nextPublishedQuarter(widget.date)
      : Future<DateTime?>.value();

  JournalLessonRepository get _repository =>
      widget.repository ?? JournalLessonRepository.instance;

  Future<JournalLesson> _read() => _repository.load(widget.date);

  Future<void> _openArchive() async {
    final saved = _repository.archive();
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lesson archive'),
        content: SizedBox(
          width: 460,
          height: 320,
          child: FutureBuilder(
            future: saved,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not open saved lessons.'),
                );
              }
              final days = snapshot.data;
              if (days == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (days.isEmpty) {
                return const Center(child: Text('No full lessons saved yet.'));
              }
              final locale = MaterialLocalizations.of(context);
              return ListView.builder(
                itemCount: days.length,
                itemBuilder: (context, index) {
                  final day = days[index];
                  return ListTile(
                    title: Text(day.title),
                    subtitle: Text(locale.formatFullDate(day.date)),
                    onTap: () =>
                        Navigator.pop(context, day.date.toIso8601String()),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'browse'),
            child: const Text('Browse dates'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'browse') {
      await _chooseDate();
    } else {
      widget.onDateChanged(DateTime.parse(choice));
    }
  }

  void _step(int days) => widget.onDateChanged(
    DateTime.utc(widget.date.year, widget.date.month, widget.date.day + days),
  );

  Future<void> _openNextQuarter(DateTime date) async {
    widget.onDateChanged(date);
    try {
      await AdultLessonRepository.instance.loadDate(date);
    } catch (_) {
      // The daily reading has its own cache and can still open.
    }
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: widget.date,
      firstDate: DateTime(1900),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (date != null && mounted) widget.onDateChanged(date);
  }

  Future<List<String>> _bibleReferences() async {
    final cached = await savedReferences;
    if (cached != null) return cached.references;
    final day = await AdultLessonRepository.instance.loadDate(widget.date);
    return day.references;
  }

  Future<void> _openBibleTexts() async {
    final references = _bibleReferences();
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bible texts'),
        content: SizedBox(
          width: 460,
          height: 320,
          child: FutureBuilder<List<String>>(
            future: references,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text(
                    'The Bible text list is unavailable for this day.',
                  ),
                );
              }
              final texts = snapshot.data;
              if (texts == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (texts.isEmpty) {
                return const Center(
                  child: Text('No Bible texts for this day.'),
                );
              }
              return ListView.builder(
                itemCount: texts.length,
                itemBuilder: (context, index) => ListTile(
                  title: Text(texts[index]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(dialogContext, texts[index]),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted && selected != null) {
      await _showLessonCitation(context, selected, textScale: widget.textScale);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: reading,
    builder: (context, snapshot) {
      final lesson = snapshot.data;
      final today = lessonDate(DateTime.now());
      final theme = Theme.of(context);
      final textScale = widget.textScale;
      final compact = useCompactJournalLessonLayout(context);
      return Column(
        children: [
          JournalLessonNavigation(
            date: widget.date,
            weeklyTitle: lesson?.weeklyTitle,
            textScale: textScale,
            onTextScaleChanged: widget.onTextScaleChanged,
            onStep: _step,
            onChooseDate: _chooseDate,
            onArchive: _openArchive,
            onToday: lessonDate(widget.date) == today
                ? null
                : () => widget.onDateChanged(today),
            nextQuarter: nextQuarter,
            onNextQuarter: _openNextQuarter,
            compact: compact,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              children: [
                if (compact && lesson?.weeklyTitle != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      lesson!.weeklyTitle!,
                      style: theme.textTheme.titleMedium!.apply(
                        fontSizeFactor: textScale,
                      ),
                    ),
                  ),
                Text(
                  lesson?.title ?? 'Sabbath School',
                  style: theme.textTheme.titleLarge!.apply(
                    fontSizeFactor: textScale,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: widget.onNotes,
                      child: const Text('Linked notes'),
                    ),
                    TextButton.icon(
                      onPressed: widget.linked ? null : widget.onLink,
                      icon: Icon(widget.linked ? Icons.check : Icons.link),
                      label: Text(
                        widget.linked ? 'Linked to this note' : 'Link this day',
                      ),
                    ),
                    if (lesson != null)
                      TextButton(
                        onPressed: _openBibleTexts,
                        child: const Text('Bible texts'),
                      ),
                  ],
                ),
                if (lesson != null) ...[
                  _JournalLessonBody(
                    key: ValueKey(widget.documentId),
                    lesson: lesson,
                    textScale: textScale,
                    date: widget.date,
                    repository: _repository.repository,
                    documentId: widget.documentId,
                    onAnnotationSaved: widget.onAnnotationSaved,
                  ),
                ] else if (snapshot.hasError) ...[
                  const Text('The full reading for this date is unavailable.'),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => setState(() => reading = _read()),
                      child: const Text('Retry'),
                    ),
                  ),
                  FutureBuilder(
                    future: savedReferences,
                    builder: (context, snapshot) => Wrap(
                      spacing: 8,
                      children: [
                        for (final reference
                            in snapshot.data?.references ?? <String>[])
                          TextButton(
                            onPressed: () => _showLessonCitation(
                              context,
                              reference,
                              textScale: textScale,
                            ),
                            child: Text(reference),
                          ),
                      ],
                    ),
                  ),
                ] else
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _JournalLessonBody extends StatefulWidget {
  const _JournalLessonBody({
    super.key,
    required this.lesson,
    required this.textScale,
    required this.date,
    required this.repository,
    this.documentId,
    this.onAnnotationSaved,
  });

  final JournalLesson lesson;
  final double textScale;
  final DateTime date;
  final JournalRepository repository;
  final String? documentId;
  final Future<void> Function(String)? onAnnotationSaved;

  @override
  State<_JournalLessonBody> createState() => _JournalLessonBodyState();
}

class _JournalLessonBodyState extends State<_JournalLessonBody> {
  late final _fragment = html.parseFragment(widget.lesson.html);
  final _taps = <(dom.Element, int), TapGestureRecognizer>{};
  late final _blocks = _readingBlocks(_fragment).toList();
  late Future<List<JournalLessonAnnotation>> _entries = _loadAnnotations();
  final _selectionArea = GlobalKey<SelectionAreaState>();
  final _selectionNotifiers = <int, SelectionListenerNotifier>{};
  final _textKeys = <int, GlobalKey>{};
  String _selectedText = '';
  ({int pointer, Offset position, String text})? _selectionTap;
  bool _menuOpen = false;

  void _selectionDown(int block, PointerDownEvent event) {
    if (event.buttons != kPrimaryButton || _selectedText.trim().isEmpty) return;
    final range = _selectionNotifiers[block]?.selection.range;
    final paragraph = _findParagraph(
      _textKeys[block]?.currentContext?.findRenderObject(),
    );
    if (range == null || paragraph == null) return;
    final offset = paragraph.globalToLocal(event.position);
    final selected = TextSelection(
      baseOffset: range.startOffset,
      extentOffset: range.endOffset,
    );
    if (paragraph
        .getBoxesForSelection(selected)
        .any((box) => box.toRect().contains(offset))) {
      _selectionTap = (
        pointer: event.pointer,
        position: event.position,
        text: _selectedText,
      );
    }
  }

  RenderParagraph? _findParagraph(RenderObject? renderObject) {
    if (renderObject is RenderParagraph) return renderObject;
    RenderParagraph? paragraph;
    renderObject?.visitChildren((child) => paragraph ??= _findParagraph(child));
    return paragraph;
  }

  void _selectionUp(
    int block,
    JournalLessonAnnotation? margin,
    PointerUpEvent event,
  ) {
    final tap = _selectionTap;
    if (tap == null || tap.pointer != event.pointer) return;
    _selectionTap = null;
    if ((event.position - tap.position).distance > 8) return;
    _openSelectionMenu(block, tap.text, margin);
  }

  Future<void> _openSelectionMenu(
    int block,
    String selection,
    JournalLessonAnnotation? margin,
  ) async {
    if (_menuOpen) return;
    _menuOpen = true;
    final date = widget.date.toIso8601String().substring(0, 10);
    final title = widget.lesson.title;
    final reference = 'Sabbath School · $date · $title';
    try {
      final choice = await showLibrarySelectionRangeActionsSheet(
        context,
        payload: LibrarySelectionRangeActionsPayload(
          referenceLabel: reference,
          previewText: selection,
          enableClearMarkup: false,
        ),
        fontScale: 1,
        showPlayFromHere: false,
        showRichCopy: false,
        showBookMarkup: false,
        onAddMarginNote: widget.documentId == null
            ? null
            : () => _editMargin(block, selection, margin?.text ?? ''),
      );
      if (!mounted) return;
      if (choice == LibrarySelectionRangeAction.copyNoCitation ||
          choice == LibrarySelectionRangeAction.copyWithCitation) {
        final content = choice == LibrarySelectionRangeAction.copyWithCitation
            ? '$selection\n\n$reference'
            : selection;
        await Clipboard.setData(ClipboardData(text: content));
      }
      if (choice == LibrarySelectionRangeAction.resetRange) {
        _selectionArea.currentState?.selectableRegion.clearSelection();
      }
    } finally {
      _menuOpen = false;
    }
  }

  Future<List<JournalLessonAnnotation>> _loadAnnotations() {
    final id = widget.documentId;
    return id == null
        ? Future.value(const [])
        : widget.repository.lessonAnnotations(id, day: widget.date);
  }

  Future<void> _save(
    int block,
    JournalAnnotationKind kind,
    String anchor,
    String text,
  ) async {
    final id = widget.documentId!;
    await widget.repository.saveLessonAnnotation(
      id,
      JournalLessonAnnotation(
        date: widget.date,
        block: block,
        kind: kind,
        anchor: anchor,
        text: text,
      ),
    );
    if (!mounted) return;
    try {
      await widget.onAnnotationSaved?.call(id);
    } catch (error) {
      // The annotation and its lesson link have already been written.
      debugPrint(
        'Could not refresh lesson links after saving an annotation. '
        '${error.runtimeType}',
      );
    }
  }

  Future<void> _editMargin(int block, String anchor, String initial) async {
    final text = await editJournalMarginNote(context, initial);
    if (text == null || !mounted) return;
    try {
      await _save(block, JournalAnnotationKind.marginNote, anchor, text);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the margin note.')),
        );
      }
      return;
    }
    if (!mounted) return;
    final entries = _loadAnnotations();
    setState(() {
      _entries = entries;
    });
  }

  @override
  void dispose() {
    for (final notifier in _selectionNotifiers.values) {
      notifier.dispose();
    }
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  Future<void> _openVerse(
    dom.Element anchor,
    String reference, {
    required bool grouped,
  }) async {
    final source = widget.lesson.verses[anchor.attributes['verse']];
    await _showLessonCitation(
      context,
      reference,
      textScale: widget.textScale,
      archivedText: source == null
          ? null
          : grouped
          ? _archivedCitation(source, reference)
          : _archivedPassageText(html.parseFragment(source)),
    );
  }

  static final _citationPrefix = lessonCitationPrefix;
  static final _translation = RegExp(r',\s*[A-Z]{2,6}\.?$');
  static final _namedCitation = RegExp(r'^(.+?)\s+\d+(?=\s*:|\.?$)');
  static final _chapterVerse = RegExp(r'^\d+\s*:');

  InlineSpan _verseLinks(dom.Element anchor) {
    final parts = anchor.text.split(';');
    String? book;
    final spans = <InlineSpan>[];
    for (var index = 0; index < parts.length; index++) {
      if (index > 0) spans.add(const TextSpan(text: ';'));
      final part = parts[index];
      final label = part.trim();
      if (label.isEmpty) {
        spans.add(TextSpan(text: part));
        continue;
      }
      var reference = label
          .replaceFirst(RegExp(r'^\('), '')
          .replaceFirst(RegExp(r'\)$'), '')
          .replaceFirst(_citationPrefix, '')
          .replaceFirst(_translation, '');
      if (_chapterVerse.hasMatch(reference)) {
        if (book != null) reference = '$book $reference';
      } else {
        book = _namedCitation.firstMatch(reference)?.group(1);
      }
      final offset = part.indexOf(label);
      if (offset > 0) spans.add(TextSpan(text: part.substring(0, offset)));
      final target = reference;
      spans.add(
        TextSpan(
          text: label,
          style: const TextStyle(
            decoration: TextDecoration.underline,
            fontWeight: FontWeight.w600,
          ),
          mouseCursor: SystemMouseCursors.click,
          recognizer: _taps.putIfAbsent(
            (anchor, index),
            () => TapGestureRecognizer()
              ..onTap = () {
                if (_selectionTap == null && !_menuOpen) {
                  _openVerse(anchor, target, grouped: parts.length > 1);
                }
              },
          ),
        ),
      );
      final end = offset + label.length;
      if (end < part.length) spans.add(TextSpan(text: part.substring(end)));
    }
    return TextSpan(children: spans);
  }

  // Grouped feed entries store several passages under one key. Match by
  // verse identity so a comma-separated verse list can span several headings.
  String? _archivedCitation(String source, String reference) {
    final fragment = html.parseFragment(source);
    final sections = <(String, List<dom.Node>)>[];
    for (final node in fragment.nodes) {
      if (node is dom.Element && const {'h2', 'h3'}.contains(node.localName)) {
        sections.add((node.text.trim(), []));
      }
      if (sections.isNotEmpty) sections.last.$2.add(node);
    }
    final names = sections
        .map((section) => _namedCitation.firstMatch(section.$1)?.group(1))
        .whereType<String>()
        .toSet()
        .toList();
    final books = [
      for (var index = 0; index < names.length; index++)
        BookRecord(
          bookNumber: index + 1,
          bookName: names[index],
          bookIndex: index,
        ),
    ];
    Set<(int, int, int)> targets(String label) => {
      for (final verse in parseLibraryCitation(label, books))
        (verse.book, verse.chapter, verse.verse),
    };

    try {
      final requested = targets(reference);
      final covered = <(int, int, int)>{};
      final passages = <String>[];
      for (final (heading, nodes) in sections) {
        final verses = targets(heading);
        if (!requested.containsAll(verses) ||
            covered.intersection(verses).isNotEmpty) {
          continue;
        }
        covered.addAll(verses);
        passages.add(
          _archivedPassageText(
            dom.DocumentFragment()
              ..nodes.addAll(nodes.map((node) => node.clone(true))),
          ),
        );
      }
      if (covered.containsAll(requested)) return passages.join('\n\n');
    } on FormatException {
      // The installed Bible can still resolve targets missing from the feed.
    }
    return null;
  }

  String _archivedPassageText(dom.DocumentFragment fragment) {
    for (final line in fragment.querySelectorAll('br')) {
      line.replaceWith(dom.Text('\n'));
    }
    for (final heading in fragment.querySelectorAll('h2, h3')) {
      heading.append(dom.Text('\n'));
    }
    return fragment.text?.trim() ?? '';
  }

  bool _hidden(dom.Element element) =>
      element.classes.contains('ss-donation-appeal') ||
      const {'script', 'style', 'iframe', 'form'}.contains(element.localName);

  InlineSpan _span(dom.Node node) {
    if (node is dom.Text) {
      return TextSpan(text: node.data.replaceAll(RegExp(r'\s+'), ' '));
    }
    if (node is! dom.Element || _hidden(node)) return const TextSpan();
    final tag = node.localName;
    if (tag == 'br') return const TextSpan(text: '\n');
    if (tag == 'a' && node.attributes.containsKey('verse')) {
      return _verseLinks(node);
    }
    return TextSpan(
      style: TextStyle(
        fontStyle: const {'em', 'i', 'blockquote'}.contains(tag)
            ? FontStyle.italic
            : null,
        fontWeight: const {'strong', 'b', 'code'}.contains(tag)
            ? FontWeight.w600
            : null,
      ),
      children: node.nodes.map(_span).toList(),
    );
  }

  Iterable<dom.Node> _readingBlocks(dom.Node parent) sync* {
    for (final node in parent.nodes) {
      if (node is dom.Element && _hidden(node)) continue;
      final tag = node is dom.Element ? node.localName : null;
      if (const {'section', 'div', 'article', 'ul', 'ol'}.contains(tag)) {
        yield* _readingBlocks(node);
      } else if (tag == 'hr' || node.text?.trim().isNotEmpty == true) {
        yield node;
      }
    }
  }

  Widget _renderBlock(
    dom.Node node,
    int index,
    Map<(int, JournalAnnotationKind), JournalLessonAnnotation> entries, {
    required bool canWrite,
  }) {
    final tag = node is dom.Element ? node.localName : null;
    if (tag == 'hr') return const Divider();
    final theme = Theme.of(context);
    final heading = const {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'}.contains(tag);
    final margin = entries[(index, JournalAnnotationKind.marginNote)];
    final reading = Listener(
      onPointerDown: (event) => _selectionDown(index, event),
      onPointerUp: (event) => _selectionUp(index, margin, event),
      onPointerCancel: (_) => _selectionTap = null,
      child: SelectionListener(
        selectionNotifier: _selectionNotifiers.putIfAbsent(
          index,
          SelectionListenerNotifier.new,
        ),
        child: Text.rich(
          tag == 'li'
              ? TextSpan(text: '•  ', children: [_span(node)])
              : _span(node),
          key: _textKeys.putIfAbsent(index, GlobalKey.new),
          style:
              (heading
                      ? theme.textTheme.titleMedium!
                      : theme.textTheme.bodyLarge!)
                  .apply(fontSizeFactor: widget.textScale),
        ),
      ),
    );
    final text = node.text!.trim().replaceAll(RegExp(r'\s+'), ' ');
    final prompt =
        node is dom.Element &&
        (tag == 'code' || node.querySelector('code') != null);
    final excerpt = String.fromCharCodes(text.runes.take(140));
    final answer = entries[(index, JournalAnnotationKind.answer)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: reading),
              if (canWrite && !heading)
                IconButton(
                  tooltip: margin == null
                      ? 'Add margin note'
                      : 'Edit margin note',
                  onPressed: () => _editMargin(
                    index,
                    excerpt.length < text.length ? '$excerpt…' : excerpt,
                    margin?.text ?? '',
                  ),
                  icon: Icon(
                    margin == null
                        ? Icons.add_comment_outlined
                        : Icons.comment_outlined,
                    size: 17,
                  ),
                ),
            ],
          ),
          if (canWrite && margin != null)
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                border: BorderDirectional(
                  start: BorderSide(color: theme.colorScheme.primary, width: 2),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Margin note', style: theme.textTheme.labelMedium),
                    Text(margin.text, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          if (canWrite && !heading && prompt)
            SelectionContainer.disabled(
              child: JournalLessonAnswerField(
                key: ValueKey(('answer', index)),
                initialAnswer: answer?.text ?? '',
                save: (value) =>
                    _save(index, JournalAnnotationKind.answer, text, value),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _entries,
    builder: (context, snapshot) {
      final canWrite = widget.documentId != null && snapshot.hasData;
      final entries = {
        for (final entry in snapshot.data ?? const <JournalLessonAnnotation>[])
          (entry.block, entry.kind): entry,
      };
      return SelectionArea(
        key: _selectionArea,
        onSelectionChanged: (value) => _selectedText = value?.plainText ?? '',
        contextMenuBuilder: (context, region) {
          final selection = _selectedText;
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: region.contextMenuAnchors,
            buttonItems: [
              ...region.contextMenuButtonItems,
              if (websterLookupTerm(selection) != null)
                ContextMenuButtonItem(
                  label: 'Define',
                  onPressed: () {
                    region.hideToolbar(false);
                    showWebsterDictionary(this.context, selection);
                  },
                ),
            ],
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (snapshot.hasError)
              const Text('Could not load your saved lesson entries.'),
            for (final (index, block) in _blocks.indexed)
              _renderBlock(block, index, entries, canWrite: canWrite),
            Text(
              'Source: Sabbath School & PM',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    },
  );
}
