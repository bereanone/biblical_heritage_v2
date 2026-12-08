import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/database/elibrary_database.dart';
import '../../../core/database/user_database.dart';
import 'library_document_canonicalizer.dart';

String libraryStudyBlockKey(String href, int index) =>
    'epub-block:${Uri.encodeComponent(normalizeLibrarySourceHref(href))}:$index';

String libraryStudyParagraphKey(String href, int index) =>
    'epub-paragraph:${Uri.encodeComponent(normalizeLibrarySourceHref(href))}:$index';

typedef _TaggedBlockRange = ({int first, int last, String tag});

class LibraryStudyTags {
  const LibraryStudyTags.empty() : _names = const {}, _ranges = const {};
  const LibraryStudyTags._(this._names, this._ranges);

  final Map<String, Set<String>> _names;
  final Map<String, List<_TaggedBlockRange>> _ranges;

  Iterable<String> namesAt(String location) sync* {
    yield* _names[location] ?? const [];
    if (!location.startsWith('epub-block:')) return;
    final separator = location.lastIndexOf(':');
    final index = int.tryParse(location.substring(separator + 1));
    if (index == null) return;
    for (final range
        in _ranges[location.substring(0, separator)] ??
            const <_TaggedBlockRange>[]) {
      if (range.first <= index && range.last >= index) yield range.tag;
    }
  }
}

/// Return the locations recorded by both eLibrary readers and Search.
Future<LibraryStudyTags> loadLibraryStudyTags(
  String itemId, {
  String relativePath = '',
  Database? tagDatabase,
  Database? libraryDatabase,
}) async {
  final db = tagDatabase ?? await UserDatabase.instance.database;
  final rows = await db.rawQuery('''
    SELECT tag AS name, note_format_json AS metadata, verse_ref AS reference
    FROM hash_tags
    WHERE book_number = 0 AND note_format_json IS NOT NULL
      AND COALESCE(deleted_at_utc, '') = '' AND COALESCE(trashed_at_utc, '') = ''
      AND COALESCE(trashed_reason, '') = '' AND COALESCE(trash_batch_id, '') = ''
    UNION
    SELECT g.name, i.note_format_json, NULL
    FROM tag_items i JOIN tag_groups g ON g.id = i.tag_group_id
    WHERE i.book_id = 0 AND g.tag_kind = 'hash' AND i.note_format_json IS NOT NULL
      AND COALESCE(i.deleted_at, '') = '' AND COALESCE(g.deleted_at, '') = ''
      AND COALESCE(i.trashed_at, '') = '' AND COALESCE(g.trashed_at, '') = ''
      AND COALESCE(i.trashed_reason, '') = '' AND COALESCE(g.trashed_reason, '') = ''
      AND COALESCE(i.trash_batch_id, '') = '' AND COALESCE(g.trash_batch_id, '') = ''
  ''');
  final byLocation = <String, Set<String>>{};
  final byRange = <String, List<_TaggedBlockRange>>{};
  final tags = LibraryStudyTags._(byLocation, byRange);
  final canonicalPrefix = 'elibrary-canonical-range:$itemId:';
  final epubPrefix = 'elibrary-range:$itemId:';
  void add(String key, String tag) =>
      byLocation.putIfAbsent(key, () => {}).add(tag);

  for (final row in rows) {
    final tag = (row['name'] as String? ?? '').trim().replaceFirst(
      RegExp(r'^#+'),
      '',
    );
    if (tag.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(row['metadata'] as String);
    } on FormatException {
      continue;
    }
    if (decoded is! Map || decoded['kind'] != 'elibrary_note') continue;
    final stable =
        (decoded['stable_ref'] ?? row['reference'])?.toString() ?? '';
    final sourceId = decoded['source_library_item_id']?.toString() ?? '';
    final sameBook = sourceId.isNotEmpty
        ? sourceId == itemId
        : stable.startsWith(canonicalPrefix) ||
              stable.startsWith(epubPrefix) ||
              (relativePath.isNotEmpty &&
                  decoded['source_relative_path'] == relativePath);
    if (!sameBook) continue;
    if (stable.startsWith(canonicalPrefix)) {
      final blockId = stable.substring(canonicalPrefix.length).split(':').first;
      if (blockId.isNotEmpty) add('canonical:$blockId', tag);
    }
    final href = decoded['source_href']?.toString().trim() ?? '';
    if (href.isEmpty) continue;
    final metadata = decoded;
    int? number(String field) =>
        int.tryParse(metadata[field]?.toString() ?? '');
    final first = number('selection_start_block_index');
    final last = number('selection_end_block_index') ?? first;
    final paragraph = number('source_paragraph_index');
    if (first != null && first >= 0 && last != null && last >= first) {
      final key = libraryStudyBlockKey(href, first);
      byRange.putIfAbsent(key.substring(0, key.lastIndexOf(':')), () => []).add(
        (first: first, last: last, tag: tag),
      );
    } else if (paragraph != null && paragraph > 0) {
      add(libraryStudyParagraphKey(href, paragraph), tag);
    }
  }

  if (byLocation.isNotEmpty || byRange.isNotEmpty) {
    final library = libraryDatabase ?? await ELibraryDatabase.instance.database;
    final sources = await library.query(
      'library_block_source_map',
      where: 'library_item_id = ?',
      whereArgs: [itemId],
    );
    for (final row in sources) {
      final href = row['source_href'] as String? ?? '';
      if (href.isEmpty) continue;
      final canonical = 'canonical:${row['block_id']}';
      final block = row['legacy_block_index'] as int?;
      final paragraph = row['legacy_paragraph_index'] as int?;
      final blockKey = block == null ? null : libraryStudyBlockKey(href, block);
      final paragraphKey = paragraph == null
          ? null
          : libraryStudyParagraphKey(href, paragraph);
      final names = {
        ...?byLocation[canonical],
        if (blockKey != null) ...tags.namesAt(blockKey),
        ...?byLocation[paragraphKey],
      };
      for (final tag in names) {
        add(canonical, tag);
        if (blockKey != null) add(blockKey, tag);
      }
    }
  }
  return tags;
}
