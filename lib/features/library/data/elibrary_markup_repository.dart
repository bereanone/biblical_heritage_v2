import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Transaction;

import '../../../core/database/elibrary_database.dart';
import '../../../core/database/elibrary_read_resolver.dart';

class ElibraryMarkupRecord {
  const ElibraryMarkupRecord({
    required this.id,
    required this.libraryItemId,
    required this.epubHref,
    required this.startBlockIndex,
    required this.startCharOffset,
    required this.endBlockIndex,
    required this.endCharOffset,
    required this.selectedTextSnapshot,
    required this.markupType,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.startTokenIndex,
    this.endTokenIndex,
    this.refStart,
    this.refEnd,
    this.compactRef,
    this.noteText,
    this.libraryTitle,
    this.deletedAt,
  });

  final int id;
  final String libraryItemId;
  final String epubHref;
  final int startBlockIndex;
  final int startCharOffset;
  final int endBlockIndex;
  final int endCharOffset;
  final int? startTokenIndex;
  final int? endTokenIndex;
  final String? refStart;
  final String? refEnd;
  final String? compactRef;
  final String selectedTextSnapshot;
  final String markupType;
  final String color;
  final String? noteText;
  final String? libraryTitle;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;

  bool get isHighlight => markupType == ElibraryMarkupRepository.highlightType;
}

class ElibraryMarkupRepository {
  static const String highlightType = 'highlight';
  static const String underlineType = 'underline';
  static const String defaultHighlightColor = '#F7D87D';

  Future<Map<String, List<ElibraryMarkupRecord>>> loadMarkupsBySectionForItem(
    String libraryItemId,
  ) async {
    final rowResult = await ELibraryReadResolver.instance
        .readWithFallback<List<Map<String, Object?>>>(
          read: (db) => db.query(
            'elibrary_markups',
            where: 'library_item_id = ?',
            whereArgs: [libraryItemId],
            orderBy: 'created_at ASC, id ASC',
          ),
          hasData: (rows) => rows.isNotEmpty,
        );
    final rows = rowResult.value;
    final result = <String, List<ElibraryMarkupRecord>>{};
    for (final row in rows) {
      final record = _recordFromRow(row);
      if (record == null || record.deletedAt != null) continue;
      result
          .putIfAbsent(record.epubHref, () => <ElibraryMarkupRecord>[])
          .add(record);
    }
    return result;
  }

  Future<Map<String, List<ElibraryMarkupRecord>>>
  loadHighlightsBySectionForItem(String libraryItemId) async {
    final bySection = await loadMarkupsBySectionForItem(libraryItemId);
    return {
      for (final entry in bySection.entries)
        if (entry.value.any((record) => record.isHighlight))
          entry.key: entry.value
              .where((record) => record.isHighlight)
              .toList(growable: false),
    };
  }

  Future<List<ElibraryMarkupRecord>> loadHighlightsByColor(String color) async {
    final normalized = _rgbKey(color);
    const table = 'elibrary_markups';
    final resolver = ELibraryReadResolver.instance;
    final primary = await resolver.primaryDatabase();
    final fallback = await resolver.fallbackDatabase();
    const matches = """
      SELECT m.*, COALESCE(NULLIF(li.title, ''), li.file_name) AS library_title
      FROM elibrary_markups m
      LEFT JOIN library_items li ON li.id = m.library_item_id AND li.deleted_at IS NULL
      WHERE m.markup_type = ? AND m.deleted_at IS NULL
        AND substr(upper(ltrim(trim(m.color), '#')), -6) = ?
      """;
    final args = [highlightType, normalized];
    final rows = await primary.rawQuery(matches, args);
    final records = rows
        .map(_recordFromRow)
        .whereType<ElibraryMarkupRecord>()
        .toList();
    if (await resolver.tableExists(fallback, table)) {
      // The primary store owns any work it has migrated, including deletions.
      final migrated = (await primary.query(
        table,
        distinct: true,
        columns: ['library_item_id'],
      )).map((row) => row['library_item_id']).toSet();
      final older = await fallback.rawQuery(matches, args);
      records.addAll(
        older
            .where((row) => !migrated.contains(row['library_item_id']))
            .map(_recordFromRow)
            .whereType<ElibraryMarkupRecord>(),
      );
    }
    records.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return records;
  }

  static String _rgbKey(String color) {
    final value = color.trim().replaceFirst('#', '').toUpperCase();
    return value.length == 8 ? value.substring(2) : value;
  }

  Future<ElibraryMarkupRecord?> saveHighlight({
    required String libraryItemId,
    required String epubHref,
    required int startBlockIndex,
    required int startCharOffset,
    required int endBlockIndex,
    required int endCharOffset,
    int? startTokenIndex,
    int? endTokenIndex,
    required String refStart,
    required String refEnd,
    required String compactRef,
    required String selectedTextSnapshot,
    String color = defaultHighlightColor,
    String markupType = highlightType,
  }) async {
    if (markupType != highlightType && markupType != underlineType) {
      throw ArgumentError.value(markupType, 'markupType');
    }
    final now = _utcNow();
    return _writeMarkups(libraryItemId, (txn) async {
      const identity =
          'library_item_id = ? AND epub_href = ? AND markup_type = ? '
          'AND start_block_index = ? AND start_char_offset = ? '
          'AND end_block_index = ? AND end_char_offset = ? '
          'AND selected_text_snapshot = ? AND deleted_at IS NULL';
      final existing = await txn.query(
        'elibrary_markups',
        where: identity,
        whereArgs: [
          libraryItemId,
          epubHref,
          markupType,
          startBlockIndex,
          startCharOffset,
          endBlockIndex,
          endCharOffset,
          selectedTextSnapshot,
        ],
        orderBy: 'id',
        limit: 1,
      );
      final values = <String, Object?>{
        'library_item_id': libraryItemId,
        'epub_href': epubHref,
        'start_block_index': startBlockIndex,
        'start_char_offset': startCharOffset,
        'end_block_index': endBlockIndex,
        'end_char_offset': endCharOffset,
        'start_token_index': startTokenIndex,
        'end_token_index': endTokenIndex,
        'ref_start': refStart,
        'ref_end': refEnd,
        'compact_ref': compactRef,
        'selected_text_snapshot': selectedTextSnapshot,
        'markup_type': markupType,
        'color': color,
        'updated_at': now,
      };
      int id;
      if (existing.isNotEmpty) {
        // Recoloring is an update. Keep the note, creation time and stable ID.
        id = (existing.single['id'] as num).toInt();
        await txn.update(
          'elibrary_markups',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        id = await txn.insert('elibrary_markups', {
          ...values,
          'created_at': now,
          'deleted_at': null,
        });
      }
      final rows = await txn.query(
        'elibrary_markups',
        where: 'id = ?',
        whereArgs: [id],
      );
      return _recordFromRow(rows.single);
    });
  }

  Future<int> clearHighlightsOverlappingSelection({
    required String libraryItemId,
    required String epubHref,
    required int startBlockIndex,
    required int startCharOffset,
    required int endBlockIndex,
    required int endCharOffset,
    bool includeUnderlines = false,
  }) async {
    final now = _utcNow();
    return _writeMarkups(
      libraryItemId,
      (txn) => txn.update(
        'elibrary_markups',
        {'updated_at': now, 'deleted_at': now},
        where:
            'library_item_id = ? AND epub_href = ? AND markup_type IN (?, ?) AND deleted_at IS NULL AND NOT ('
            'end_block_index < ? OR '
            '(end_block_index = ? AND end_char_offset <= ?) OR '
            'start_block_index > ? OR '
            '(start_block_index = ? AND start_char_offset >= ?)'
            ')',
        whereArgs: [
          libraryItemId,
          epubHref,
          highlightType,
          includeUnderlines ? underlineType : highlightType,
          startBlockIndex,
          startBlockIndex,
          startCharOffset,
          endBlockIndex,
          endBlockIndex,
          endCharOffset,
        ],
      ),
    );
  }

  Future<ElibraryMarkupRecord?> moveHighlightToColor(
    ElibraryMarkupRecord markup,
    String color,
  ) => _editHighlight(markup, {'color': color});

  Future<ElibraryMarkupRecord?> moveHighlightToTrash(
    ElibraryMarkupRecord markup,
  ) => _editHighlight(markup, {'deleted_at': _utcNow()});

  Future<ElibraryMarkupRecord?> restoreHighlight(ElibraryMarkupRecord markup) =>
      _editHighlight(markup, {'deleted_at': null});

  Future<ElibraryMarkupRecord?> _editHighlight(
    ElibraryMarkupRecord markup,
    Map<String, Object?> change,
  ) {
    return _writeMarkups(markup.libraryItemId, (txn) async {
      // Legacy migration assigns fresh IDs. Match the saved range and
      // revision so a stale result cannot edit a different mark.
      const table = 'elibrary_markups';
      final deletedAt = markup.deletedAt;
      final matches = await txn.query(
        table,
        where:
            'library_item_id = ? AND epub_href = ? AND markup_type = ? '
            'AND start_block_index = ? AND start_char_offset = ? '
            'AND end_block_index = ? AND end_char_offset = ? '
            'AND selected_text_snapshot = ? AND color = ? '
            "AND COALESCE(created_at, '') = ? AND COALESCE(updated_at, '') = ? "
            'AND deleted_at ${deletedAt == null ? 'IS NULL' : '= ?'}',
        whereArgs: [
          markup.libraryItemId,
          markup.epubHref,
          highlightType,
          markup.startBlockIndex,
          markup.startCharOffset,
          markup.endBlockIndex,
          markup.endCharOffset,
          markup.selectedTextSnapshot,
          markup.color,
          markup.createdAt,
          markup.updatedAt,
          ?deletedAt,
        ],
        limit: 2,
      );
      if (matches.length != 1) return null;
      final original = matches.single;
      final updated = {
        ...change,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      await txn.update(
        table,
        updated,
        where: 'id = ?',
        whereArgs: [original['id']],
      );
      return _recordFromRow({...original, ...updated});
    });
  }

  Future<T> _writeMarkups<T>(
    String itemId,
    Future<T> Function(Transaction) write,
  ) async {
    const table = 'elibrary_markups';
    const where = 'library_item_id = ?';
    final resolver = ELibraryReadResolver.instance;
    final db = await ELibraryDatabase.instance.database;
    final args = [itemId];
    List<Map<String, Object?>> older = const [];
    if (!await resolver.tableHasRows(
      db,
      table,
      where: where,
      whereArgs: args,
    )) {
      final fallback = await resolver.fallbackDatabase();
      if (await resolver.tableExists(fallback, table)) {
        older = await fallback.query(
          table,
          where: where,
          whereArgs: args,
          orderBy: 'id',
        );
      }
    }
    return db.transaction((txn) async {
      if (older.isNotEmpty &&
          (await txn.query(
            table,
            columns: ['id'],
            where: where,
            whereArgs: args,
            limit: 1,
          )).isEmpty) {
        // The first edit makes this store authoritative for the work.
        // Copy the older ranges and notes before saving or removing a mark.
        for (final row in older) {
          await txn.insert(table, Map.of(row)..remove('id'));
        }
      }
      return write(txn);
    });
  }

  ElibraryMarkupRecord? _recordFromRow(Map<String, Object?> row) {
    final idValue = row['id'];
    final libraryItemId = row['library_item_id']?.toString() ?? '';
    final epubHref = row['epub_href']?.toString() ?? '';
    final selectedTextSnapshot =
        row['selected_text_snapshot']?.toString() ?? '';
    final markupType = row['markup_type']?.toString() ?? '';
    final color = row['color']?.toString() ?? '';
    if (idValue == null ||
        libraryItemId.isEmpty ||
        epubHref.isEmpty ||
        selectedTextSnapshot.isEmpty ||
        markupType.isEmpty ||
        color.isEmpty) {
      return null;
    }
    return ElibraryMarkupRecord(
      id: (idValue as num).toInt(),
      libraryItemId: libraryItemId,
      epubHref: epubHref,
      startBlockIndex: (row['start_block_index'] as num?)?.toInt() ?? 0,
      startCharOffset: (row['start_char_offset'] as num?)?.toInt() ?? 0,
      endBlockIndex: (row['end_block_index'] as num?)?.toInt() ?? 0,
      endCharOffset: (row['end_char_offset'] as num?)?.toInt() ?? 0,
      startTokenIndex: (row['start_token_index'] as num?)?.toInt(),
      endTokenIndex: (row['end_token_index'] as num?)?.toInt(),
      refStart: row['ref_start']?.toString(),
      refEnd: row['ref_end']?.toString(),
      compactRef: row['compact_ref']?.toString(),
      selectedTextSnapshot: selectedTextSnapshot,
      markupType: markupType,
      color: color,
      noteText: row['note_text']?.toString(),
      libraryTitle: row['library_title']?.toString(),
      createdAt: row['created_at']?.toString() ?? '',
      updatedAt: row['updated_at']?.toString() ?? '',
      deletedAt: row['deleted_at']?.toString(),
    );
  }

  String _utcNow() {
    final now = DateTime.now().toUtc();
    final iso = now.toIso8601String();
    return iso.contains('.') ? iso.replaceFirst(RegExp(r'\.\d+Z$'), 'Z') : iso;
  }
}
