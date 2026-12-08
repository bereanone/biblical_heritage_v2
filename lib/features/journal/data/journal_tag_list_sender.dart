import 'dart:io';

import '../../reader/presentation/tag_quick_apply_helper.dart';
import 'journal_tag_bridge.dart';
import 'journal_tag_list.dart';

/// Sends a Journal page to a #tag list, entry by entry.
///
/// Entries are first added under a temporary name, so nothing in the list
/// changes until every entry and picture is in place; if anything fails,
/// what was added is removed again. Only then does the list change: for a
/// list coming back from the Journal ([JournalTagListMode.update]), entries
/// still as they arrived are kept exactly as they were (links, sources and
/// pictures included), and entries that were changed or deleted on the page
/// go to the Trash, where they can be restored.

enum JournalTagListMode {
  /// A new list with its own name.
  newList,

  /// New entries at the end of an existing list.
  append,

  /// The list the page came from, made to match the page.
  update,
}

/// Entries that keep the list from being sent.
class JournalTagListProblems implements Exception {
  const JournalTagListProblems(this.problems);
  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

typedef JournalTagListSent = ({
  String tag,
  int kept,
  int added,
  int removed,
  int pictures,
});

/// What sending in [mode] would do to [existing], before anything changes.
({int kept, int added, int removed}) journalTagListPlan(
  JournalTagListDraft draft,
  List<HashTagEntry> existing,
  JournalTagListMode mode,
) {
  final kept = _kept(draft, existing, mode);
  return (
    kept: kept.length,
    added: draft.entries.length - kept.length,
    removed: mode == JournalTagListMode.update
        ? existing.length - kept.length
        : 0,
  );
}

Map<int, HashTagEntry> _kept(
  JournalTagListDraft draft,
  List<HashTagEntry> existing,
  JournalTagListMode mode,
) {
  if (mode != JournalTagListMode.update) return const {};
  final byKey = {
    for (final entry in existing) (entry.id, entry.isNormalized): entry,
  };
  final kept = <int, HashTagEntry>{};
  for (final (index, entry) in draft.entries.indexed) {
    final source = entry.source;
    if (source == null || !entry.unchanged) continue;
    // A copied entry appears twice; only the first copy keeps the original.
    final match = byKey.remove((source.id, source.normalized));
    if (match != null) kept[index] = match;
  }
  return kept;
}

Future<JournalTagListSent> journalSendTagList({
  required HashTagRepository repository,
  required JournalTagListDraft draft,
  required String name,
  required JournalTagListMode mode,
  String? category,
  String? mediaRoot,
}) async {
  final tag = _checked(repository, draft, name, mode);
  final existing = mode == JournalTagListMode.newList
      ? const <HashTagEntry>[]
      : await repository.loadEntries(tag, category: category);
  final kept = _kept(draft, existing, mode);
  final staged = _Staged();
  await staged.add(repository, draft, kept, mediaRoot);

  // Everything is in place; now the list itself changes.
  final removed = mode == JournalTagListMode.update
      ? await _trashRemoved(repository, existing, kept)
      : 0;
  await _order(
    repository,
    draft,
    kept,
    staged.added,
    tag: tag,
    category: category,
    after: mode == JournalTagListMode.append ? _highestOrder(existing) : 0,
  );
  await _forget(repository, staged.temporaries);
  return (
    tag: tag,
    kept: kept.length,
    added: staged.added.length,
    removed: removed,
    pictures: staged.pictures,
  );
}

/// The list's tag name, once the page is known to be ready to send.
String _checked(
  HashTagRepository repository,
  JournalTagListDraft draft,
  String name,
  JournalTagListMode mode,
) {
  final tag = repository.normalizeTagName(name);
  if (tag.isEmpty) throw const FormatException('Name the #tag list.');
  if (draft.entries.isEmpty) {
    throw const FormatException('There are no entries on this page to send.');
  }
  final problems = draft.problems(
    keepUnchanged: mode == JournalTagListMode.update,
  );
  if (problems.isNotEmpty) throw JournalTagListProblems(problems);
  return tag;
}

/// The new and changed entries, added under temporary names first so a
/// failure part way leaves the list as it was.
class _Staged {
  final added = <int, List<int>>{};
  final files = <File>[];
  final temporaries = <String>[];
  var pictures = 0;

  Future<void> add(
    HashTagRepository repository,
    JournalTagListDraft draft,
    Map<int, HashTagEntry> kept,
    String? mediaRoot,
  ) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    try {
      final root = mediaRoot ?? await journalTagMediaRoot();
      for (final (index, entry) in draft.entries.indexed) {
        if (kept.containsKey(index)) continue;
        await _addOne(repository, entry, index, '#journalsend$stamp', root);
      }
    } catch (_) {
      await _undo(repository);
      rethrow;
    }
  }

  Future<void> _addOne(
    HashTagRepository repository,
    JournalTagEntryDraft entry,
    int index,
    String temporary,
    String root,
  ) async {
    if (entry.isScripture) temporaries.add(temporary = '${temporary}x$index');
    final ids = entry.isScripture
        ? await _addScripture(repository, entry, temporary)
        : [await _addNote(repository, entry, temporary)];
    added[index] = ids;
    files.addAll(
      await journalAttachTagPictures(
        repository: repository,
        entryId: ids.first,
        pictures: entry.pictures,
        root: root,
      ),
    );
    pictures += entry.pictures.length;
  }

  Future<void> _undo(HashTagRepository repository) async {
    journalRemoveFiles(files);
    for (final id in added.values.expand((ids) => ids)) {
      await repository.hardDeleteInsertedEntryForRollback(id);
    }
    await _forget(repository, temporaries);
  }
}

/// Moves the list's entries that are no longer on the page to the Trash.
Future<int> _trashRemoved(
  HashTagRepository repository,
  List<HashTagEntry> existing,
  Map<int, HashTagEntry> kept,
) async {
  final keptKeys = {
    for (final entry in kept.values) (entry.id, entry.isNormalized),
  };
  var removed = 0;
  for (final entry in existing) {
    if (keptKeys.contains((entry.id, entry.isNormalized))) continue;
    await repository.deleteEntry(entry.id, normalized: entry.isNormalized);
    removed++;
  }
  return removed;
}

int _highestOrder(List<HashTagEntry> entries) => entries.fold<int>(
  0,
  (highest, entry) => entry.sortOrder > highest ? entry.sortOrder : highest,
);

/// Puts every entry in the page's order, after [after], moving the new
/// rows from their temporary names into the list.
Future<void> _order(
  HashTagRepository repository,
  JournalTagListDraft draft,
  Map<int, HashTagEntry> kept,
  Map<int, List<int>> added, {
  required String tag,
  required String? category,
  required int after,
}) async {
  var order = after;
  for (var index = 0; index < draft.entries.length; index++) {
    if (kept[index] case final entry?) {
      await repository.updateEntry(
        id: entry.id,
        normalized: entry.isNormalized,
        values: {'sort_order': ++order},
      );
      continue;
    }
    for (final id in added[index] ?? const <int>[]) {
      await repository.updateEntry(
        id: id,
        values: {'tag': tag, 'category': category, 'sort_order': ++order},
      );
    }
  }
}

/// A Bible entry, read by the #tag screens' own list reader so its
/// reference links to the Bible. Its rows are returned in order.
Future<List<int>> _addScripture(
  HashTagRepository repository,
  JournalTagEntryDraft entry,
  String temporary,
) async {
  final body = entry.scriptureLines.join('\n');
  final result = await repository.importSharedListFromText(
    '$temporary\n\n$body',
  );
  if (result == null || result.insertedCount == 0) {
    throw StateError('“${entry.title}” could not be added.');
  }
  final rows = await repository.loadEntries(result.tag);
  if (rows.isEmpty) throw StateError('“${entry.title}” could not be added.');
  return [for (final row in rows) row.id];
}

/// A note entry: its first line is its name, and the rest its note.
Future<int> _addNote(
  HashTagRepository repository,
  JournalTagEntryDraft entry,
  String temporary,
) async {
  final lines = entry.lines;
  final titled =
      lines.length > 1 && entry.title.length <= journalTagEntryMaxTitle;
  final note = (titled ? lines.skip(1) : lines).join('\n').trim();
  final id = await repository.insertNoteItem(
    tag: temporary,
    noteText: note,
    noteFormatJson: titled
        ? buildBibleItemOverlayJson(userTitle: entry.title)
        : null,
    allowBlank: true,
  );
  if (id <= 0) throw StateError('“${entry.title}” could not be added.');
  return id;
}

/// Clears the category the list reader saved for each temporary name.
Future<void> _forget(
  HashTagRepository repository,
  List<String> temporaries,
) async {
  for (final temporary in temporaries) {
    try {
      await repository.saveTagCategory(temporary, '');
    } catch (_) {
      // A leftover setting for an empty name is harmless.
    }
  }
}
