part of 'tag_detail_screen.dart';

/// A #tag list written out as text and HTML: for the clipboard, for sharing,
/// and for inserting into a Journal page.
///
/// For the Journal ([journal] true) each picture is passed as its file,
/// which the Journal embeds in the page; the list's name line and each
/// entry's first line are marked, so a list sent back from the Journal keeps
/// its entries; and Bible verses and quotations read as quotations, their
/// words first and the reference or source after them.
class _TagListExport {
  _TagListExport(this.state, {required this.journal, this.mediaRoot});

  final _HashTagDetailScreenState state;
  final bool journal;
  final String? mediaRoot;
  final lines = <String>[];
  final _rich = <int, String>{};
  final _marks = <int, String>{};

  static const _attribute = HtmlEscape(HtmlEscapeMode.attribute);

  void header(String tag, int count, {required bool sharing}) {
    lines.addAll([
      if (sharing) ...[
        'Shared from the Biblical Heritage #StudyBible app.',
        '',
        'For instructions on using the app, visit BiblicalHeritage.net.',
        '',
        '$tag ($count item${count == 1 ? '' : 's'})',
      ] else
        tag,
      '',
    ]);
  }

  Future<void> add(HashTagEntry entry) async {
    if (journal) {
      _marks[lines.length] = '${entry.id}:${entry.isNormalized ? 1 : 0}';
    }
    if (state._isNoteOnlyEntry(entry)) {
      _addNote(entry);
    } else if (state._eLibraryNoteMetadata(entry) case final metadata?) {
      _addQuote(entry, metadata);
    } else {
      await _addVerses(entry);
    }
    lines.add('');
  }

  void _images(HashTagEntry entry, String label) {
    for (final reference in entry.mediaRefs) {
      final root = mediaRoot;
      if (root != null) {
        final path = p.isAbsolute(reference)
            ? reference
            : p.join(root, p.normalize(reference));
        _rich[lines.length] =
            '<img data-tag-media="${_attribute.convert(path)}" '
            'alt="${_attribute.convert(label)}">';
      }
      lines.add('[Image: $label]');
    }
  }

  void _note(String text, String? formatJson, {required bool prefixed}) {
    if (text.isEmpty) return;
    final html = studyExportHtml(text, formatJson: formatJson);
    _rich[lines.length] = prefixed ? 'Note: $html' : html;
    lines.add(prefixed ? 'Note: ${text.replaceAll('\n', ' ')}' : text);
  }

  /// Note-only cards: standalone notes and image-only items.
  void _addNote(HashTagEntry entry) {
    final label = state._friendlyNoteLabel(entry);
    lines.add(label);
    _images(entry, '$label image');
    _note(
      state._entryNoteText(entry).trim(),
      entry.noteFormatJson,
      prefixed: false,
    );
  }

  /// eLibrary cards: a quotation and its source.
  void _addQuote(HashTagEntry entry, _ELibraryNoteMetadata metadata) {
    final title = (state._eLibraryNoteTitle(entry) ?? '').trim();
    final source = title.isNotEmpty && !title.startsWith('note:');
    if (source && !journal) lines.add(title);
    _images(entry, title.isNotEmpty ? '$title image' : 'image');
    final note = entry.noteText?.trim() ?? '';
    final excerpt = [
      entry.displayTextOverride?.trim() ?? '',
      metadata.excerpt.trim(),
      metadata.selectedTextSnapshot.trim(),
      note,
      metadata.sourceParagraph.trim(),
    ].firstWhere((text) => text.isNotEmpty, orElse: () => '');
    if (excerpt.isNotEmpty) lines.add('"$excerpt"');
    if (source && journal) lines.add('— $title');
    if (note.isNotEmpty && note != excerpt) {
      lines.add('Note: ${note.replaceAll('\n', ' ')}');
    }
  }

  /// Bible cards: the verses and their reference.
  Future<void> _addVerses(HashTagEntry entry) async {
    final bookName =
        state._bookNames[entry.bookNumber] ?? 'Book ${entry.bookNumber}';
    final citation = state._displayCitationForEntry(entry, bookName: bookName);
    if (citation.isNotEmpty && !journal) lines.add(citation);
    _images(entry, citation.isNotEmpty ? '$citation image' : 'image');
    final override = entry.displayTextOverride?.trim() ?? '';
    final verses = override.isNotEmpty ? override : entry.numberedVerseText;
    if (verses.isNotEmpty) {
      _rich[lines.length] = studyExportHtml(
        verses,
        formatJson: override.isNotEmpty ? entry.displayTextFormatJson : null,
      );
      lines.add(verses);
    } else {
      final resolved = formatBibleRangeForDisplay(
        await loadBibleRangeText(
          bookNumber: entry.bookNumber,
          chapter: entry.chapter,
          verseStart: entry.verse,
          verseEnd: entry.verseEnd,
        ),
        verseStart: entry.verse,
        verseEnd: entry.verseEnd,
      );
      if (resolved.isNotEmpty) lines.add(resolved);
    }
    if (citation.isNotEmpty && journal) lines.add('— $citation');
    _note(
      state._entryNoteText(entry).trim(),
      entry.noteFormatJson,
      prefixed: true,
    );
  }

  ({String text, String html}) result(String tag, {required bool sharing}) => (
    text: lines.join('\n').trimRight(),
    html: [
      for (var index = 0; index < lines.length; index++)
        _line(index, tag, sharing: sharing),
    ].join(),
  );

  String _line(int index, String tag, {required bool sharing}) {
    final content = _rich[index] ?? studyExportHtml(lines[index]);
    if (!journal) return '<div>$content</div>';
    final mark = index == 0 && !sharing
        ? ' data-tag-list="${_attribute.convert(tag)}"'
        : _marks[index] == null
        ? ''
        : ' data-tag-entry="${_marks[index]}"';
    return '<p$mark>$content</p>';
  }
}
