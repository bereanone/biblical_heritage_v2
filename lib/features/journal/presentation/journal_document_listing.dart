import 'package:flutter/material.dart';

import '../../pdf/pdf_review.dart';
import '../data/journal_repository.dart';
import 'journal_document_search.dart';

/// How the documents window orders its rows. Folders always come first and
/// pinned documents lead the rest, whichever order is chosen.
enum JournalDocumentSort {
  modified('Date', 'Date modified (newest first)'),
  name('Name', 'Name (A to Z)'),
  type('Type', 'Type, then name');

  const JournalDocumentSort(this.label, this.menuLabel);
  final String label, menuLabel;
}

/// Which kinds of rows the documents window shows.
enum JournalDocumentKind {
  all('All'),
  documents('Documents'),
  pdfs('PDFs');

  const JournalDocumentKind(this.label);
  final String label;
}

sealed class JournalListItem {
  const JournalListItem();
  String get key;
}

final class JournalFolderItem extends JournalListItem {
  const JournalFolderItem(this.folder);
  final JournalFolder folder;
  @override
  String get key => 'f:${folder.id}';
}

final class JournalNoteItem extends JournalListItem {
  const JournalNoteItem(this.entry);
  final JournalDocumentSearchEntry entry;
  @override
  String get key => 'n:${entry.note.id}';
}

final class JournalPdfItem extends JournalListItem {
  const JournalPdfItem(this.pdf);
  final RecentPdf pdf;
  @override
  String get key => 'p:${pdf.path}';
}

DateTime? journalPdfDay(RecentPdf pdf) =>
    pdf.lastUsed == null ? null : DateUtils.dateOnly(pdf.lastUsed!);

/// Every day the date finder can jump to: when a document was created or
/// last changed, and when a recent PDF was last opened.
Set<DateTime> journalListDays(
  List<JournalDocumentSearchEntry> entries,
  List<RecentPdf> pdfs,
) => {
  for (final entry in entries) ...[entry.day, entry.modifiedDay],
  ...pdfs.map(journalPdfDay).nonNulls,
};

/// Builds the rows for one view of the documents window.
List<JournalListItem> journalListItems({
  required List<JournalDocumentSearchEntry> entries,
  required Iterable<JournalFolder> folders,
  required List<RecentPdf> pdfs,
  required int? folderId,
  required JournalDocumentQuery query,
  required DateTime? date,
  required bool trash,
  required bool moving,
  required JournalDocumentKind kind,
  required JournalDocumentSort sort,
}) {
  final finding = !trash && (!query.isEmpty || date != null);
  final noteRows = kind == JournalDocumentKind.pdfs
      ? const <JournalNoteItem>[]
      : [
          for (final entry in entries)
            if (trash ||
                (finding
                    ? _found(entry, query, date)
                    : entry.note.folderId == folderId))
              JournalNoteItem(entry),
        ];
  final showPdfs =
      !trash &&
      !moving &&
      _listsPdfs(kind, finding: finding, top: folderId == null);
  final rows = <JournalListItem>[
    ...noteRows,
    if (showPdfs) ..._pdfRows(pdfs, query, date),
  ]..sort((a, b) => _compare(a, b, sort));
  final showFolders = !trash && !finding && kind != JournalDocumentKind.pdfs;
  return [if (showFolders) ..._folderRows(folders, folderId), ...rows];
}

/// Recent PDFs live outside the folders, so they join the top level, any
/// search, and the PDFs view.
bool _listsPdfs(
  JournalDocumentKind kind, {
  required bool finding,
  required bool top,
}) =>
    kind == JournalDocumentKind.pdfs ||
    (kind != JournalDocumentKind.documents && (finding || top));

bool _found(
  JournalDocumentSearchEntry entry,
  JournalDocumentQuery query,
  DateTime? date,
) =>
    (date == null || entry.day == date || entry.modifiedDay == date) &&
    query.matches(entry);

List<JournalFolderItem> _folderRows(
  Iterable<JournalFolder> folders,
  int? parentId,
) =>
    (folders.where((folder) => folder.parentId == parentId).toList()..sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        ))
        .map(JournalFolderItem.new)
        .toList();

List<JournalPdfItem> _pdfRows(
  List<RecentPdf> pdfs,
  JournalDocumentQuery query,
  DateTime? date,
) => [
  for (final pdf in pdfs)
    if ((date == null || journalPdfDay(pdf) == date) &&
        query.matchesFileName(pdf.name))
      JournalPdfItem(pdf),
];

bool _pinned(JournalListItem item) =>
    item is JournalNoteItem && item.entry.note.pinned;

String _name(JournalListItem item) => switch (item) {
  JournalNoteItem(:final entry) => entry.displayName,
  JournalPdfItem(:final pdf) => pdf.name,
  JournalFolderItem(:final folder) => folder.name,
}.toLowerCase();

String _type(JournalListItem item) => switch (item) {
  JournalNoteItem(:final entry) => entry.kindLabel,
  JournalPdfItem() => 'PDF',
  JournalFolderItem() => '',
};

DateTime _date(JournalListItem item) => switch (item) {
  JournalNoteItem(:final entry) => entry.modified,
  JournalPdfItem(:final pdf) =>
    pdf.lastUsed ?? DateTime.fromMillisecondsSinceEpoch(0),
  JournalFolderItem() => DateTime.fromMillisecondsSinceEpoch(0),
};

int _compare(JournalListItem a, JournalListItem b, JournalDocumentSort sort) {
  if (_pinned(a) != _pinned(b)) return _pinned(a) ? -1 : 1;
  final order = switch (sort) {
    JournalDocumentSort.modified => _date(b).compareTo(_date(a)),
    JournalDocumentSort.name => 0,
    JournalDocumentSort.type => _type(a).compareTo(_type(b)),
  };
  return order != 0 ? order : _name(a).compareTo(_name(b));
}

/// A short date for a row: the time for today, month and day for this
/// year, and the full short date for anything older.
String journalRowDate(BuildContext context, DateTime when) {
  final strings = MaterialLocalizations.of(context);
  final now = DateTime.now();
  if (DateUtils.isSameDay(now, when)) {
    return strings.formatTimeOfDay(TimeOfDay.fromDateTime(when));
  }
  if (now.year == when.year) return strings.formatShortMonthDay(when);
  return strings.formatShortDate(when);
}
