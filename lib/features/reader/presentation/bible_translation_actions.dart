import 'package:flutter/material.dart';

import '../../journal/data/journal_repository.dart';
import '../../journal/presentation/study_location_notes.dart';
import '../../promises/presentation/add_promise_dialog.dart';
import '../data/bible_memory_repository.dart';
import '../data/bible_markup_repository.dart';
import '../data/highlights_repository.dart';
import 'highlight_popup.dart';
import 'tag_quick_apply_helper.dart';
import 'tag_screen_launcher.dart';
import 'viewer_passage_models.dart';
import 'viewer_range_actions_sheet.dart';
import 'viewer_range_selection.dart';
import 'viewer_selection_clipboard.dart';

/// One edition's wording paired with the existing Bible verse identities.
class BibleTranslationRange {
  BibleTranslationRange({
    required this.bookName,
    required this.edition,
    required this.lines,
    required this.words,
  }) : assert(lines.isNotEmpty && lines.length == words.length);

  final String bookName, edition;
  final List<VerseLine> lines;
  final List<String> words;

  VerseLine get first => lines.first;
  VerseLine get last => lines.last;
  String ref(VerseLine line) => '$bookName ${line.chapter}:${line.verse}';
  List<String> get refs => lines.map(ref).toList();
  String get reference =>
      lines.length == 1 ? ref(first) : '${ref(first)}–${last.verse}';
  String get citation => '$reference ($edition)';
  String get text => words.where((verse) => verse.isNotEmpty).join('\n');
  String get numberedText => [
    for (final (index, verse) in words.indexed)
      if (verse.isNotEmpty) '${lines[index].verse} $verse',
  ].join('\n');

  Future<ViewerRangeAction?> showActions(
    BuildContext context, {
    required double fontScale,
    required bool allowPromises,
    required bool allowPlayback,
  }) => showViewerRangeActionsSheet(
    context,
    payload: ViewerRangeActionsPayload(
      label: citation,
      previewText: numberedText.isEmpty
          ? 'No verse text in this edition.'
          : numberedText,
      startLabel: ref(first),
      endLabel: ref(last),
    ),
    fontScale: fontScale,
    allowPromises: allowPromises && text.isNotEmpty,
    allowPlayback: allowPlayback,
    allowStudyNotes: true,
    allowCopy: text.isNotEmpty,
    verseMarkupOnly: true,
    playbackLabel: 'Play KJV from here',
    memoryLabel: 'Add to KJV Memory',
    selectionHelp:
        'Select words and open Range Actions, or use the Range Actions button beside an edition. Extend Range includes whole verses from this chapter.',
  );

  /// Returns whether the shared verse highlights may have changed.
  Future<bool> apply(
    BuildContext context,
    ViewerRangeAction action, {
    required double fontScale,
    Future<void> Function(JournalDocument)? onEditNote,
    Future<void> Function(int)? onOpenReader,
  }) async {
    switch (action) {
      case ViewerRangeAction.copyNoCitation:
        await copyViewerSelectionToClipboard(
          selectedText: text,
          citation: citation,
          includeCitation: false,
        );
      case ViewerRangeAction.copyWithCitation:
        await copyViewerSelectionToClipboard(
          selectedText: numberedText,
          citation: citation,
          includeCitation: true,
        );
      case ViewerRangeAction.highlight:
        return await showHighlightPopup(context, verseRefs: refs) == true;
      case ViewerRangeAction.clearMarkup:
        await HighlightsRepository().removeHighlightsForVerseRefs(refs);
        return true;
      case ViewerRangeAction.addHashTag:
      case ViewerRangeAction.addDollarTag:
        await _tag(
          context,
          fontScale,
          useDefault: action == ViewerRangeAction.addHashTag,
          onOpenReader: onOpenReader,
        );
      case ViewerRangeAction.addStudyNote:
        await addStudyLocationNote(
          context,
          [
            for (final line in lines)
              JournalContext.verse(
                line.bookNumber,
                line.chapter,
                line.verse,
                ref(line),
              ),
          ],
          reference,
          onEdit: onEditNote,
        );
      case ViewerRangeAction.addToPromises:
        await showDialog<bool>(
          context: context,
          builder: (_) => AddPromiseDialog(
            text: text,
            reference: citation,
            lookupReference: refs.join('; '),
          ),
        );
      case ViewerRangeAction.addToMemory:
        await BibleMemoryRepository().upsertPassage(
          bookNumber: first.bookNumber,
          bookName: bookName,
          chapter: first.chapter,
          verse: first.verse,
          endChapter: last.chapter,
          endVerse: last.verse,
          verseText: lines.map((line) => line.text.trim()).join(' '),
        );
        if (context.mounted) _message(context, 'Added to KJV Memory.');
      case ViewerRangeAction.viewTags:
        final tags = await BibleMarkupRepository().loadTagNamesForVerses(lines);
        if (!context.mounted) return false;
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('# Tags for $reference'),
            scrollable: true,
            content: Text(
              tags.isEmpty
                  ? 'These verses have no tags.'
                  : tags.map((tag) => '#$tag').join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      case ViewerRangeAction.playFromHere:
      case ViewerRangeAction.extendRange:
      case ViewerRangeAction.resetRange:
        break;
    }
    return false;
  }

  Future<void> _tag(
    BuildContext context,
    double fontScale, {
    required bool useDefault,
    Future<void> Function(int)? onOpenReader,
  }) async {
    if (useDefault) {
      final repository = HashTagRepository();
      final tag = repository.normalizeTagName(
        await repository.loadDefaultTag() ?? '',
      );
      if (tag.isNotEmpty) {
        final category = await repository.loadDefaultTagCategory();
        final result = await repository.addBibleRangeToTag(
          tag: tag,
          bookNumber: first.bookNumber,
          chapter: first.chapter,
          verseStart: first.verse,
          verseEnd: last.verse,
          category: category,
        );
        if (context.mounted) {
          _message(
            context,
            result.inserted > 0 ? 'Added to #$tag.' : 'Already in #$tag.',
          );
        }
        return;
      }
    }
    if (!context.mounted) return;
    await showHashTagScreen(
      Navigator.of(context),
      passage: PassageData(
        bookNumber: first.bookNumber,
        bookName: bookName,
        chapter: first.chapter,
        lines: lines,
      ),
      selection: ViewerRangeSelection(
        startBlockId: first.blockId,
        endBlockId: last.blockId,
      ),
      selectionTargets: [
        for (final line in lines)
          HashTagTarget(
            bookNumber: line.bookNumber,
            chapter: line.chapter,
            verse: line.verse,
            verseRef: '${line.bookNumber}:${line.chapter}:${line.verse}',
          ),
      ],
      fontScale: fontScale,
      onSelectBlockId: onOpenReader,
    );
  }

  void _message(BuildContext context, String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
}
