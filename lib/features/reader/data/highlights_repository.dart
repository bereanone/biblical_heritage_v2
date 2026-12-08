import 'package:flutter/material.dart';

import '../../../core/database/user_database.dart';
import 'highlight_groups_repository.dart';

class VerseHighlightRecord {
  const VerseHighlightRecord({
    required this.id,
    required this.groupId,
    required this.verseRef,
    required this.colorHex,
    this.startToken,
    this.endToken,
    this.startWord,
    this.endWord,
  });

  final int id;
  final int groupId;
  final String verseRef;
  final String colorHex;
  final int? startToken;
  final int? endToken;
  final int? startWord;
  final int? endWord;

  bool get isTokenLevel => startToken != null && endToken != null;

  bool get isWholeVerse => !isTokenLevel;

  Color get color {
    final normalized = colorHex.replaceFirst('#', '');
    return Color(0xFF000000 | int.parse(normalized, radix: 16));
  }
}

class HighlightsRepository {
  Future<List<HighlightGroupRecord>> loadGroups() async {
    return HighlightGroupsRepository().loadGroups();
  }

  Future<void> applyHighlight({
    required int groupId,
    required String verseRef,
  }) async {
    await applyHighlightToVerseRefs(groupId: groupId, verseRefs: [verseRef]);
  }

  Future<void> applyHighlightToVerseRefs({
    required int groupId,
    required List<String> verseRefs,
  }) async {
    if (verseRefs.isEmpty) return;
    final db = await UserDatabase.instance.database;
    final batch = db.batch();
    for (final verseRef in verseRefs) {
      batch.delete(
        'highlights',
        where:
            'verse_ref = ? AND deleted_at IS NULL AND start_token IS NULL AND end_token IS NULL',
        whereArgs: [verseRef],
      );
      batch.insert('highlights', {
        'group_id': groupId,
        'verse_ref': verseRef,
        'start_token': null,
        'end_token': null,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<void> applyHighlightToTokenRanges({
    required int groupId,
    required List<TokenHighlightSelection> selections,
  }) async {
    if (selections.isEmpty) return;
    final db = await UserDatabase.instance.database;
    final batch = db.batch();
    for (final item in selections) {
      if (item.startToken == null || item.endToken == null) {
        batch.delete(
          'highlights',
          where:
              'verse_ref = ? AND deleted_at IS NULL AND start_token IS NULL AND end_token IS NULL',
          whereArgs: [item.verseRef],
        );
        continue;
      }
      batch.delete(
        'highlights',
        where:
            'verse_ref = ? AND deleted_at IS NULL AND start_token IS NOT NULL AND end_token IS NOT NULL AND ((? IS NOT NULL AND start_word IS NOT NULL AND start_word <= ? AND end_word >= ?) OR ((? IS NULL OR start_word IS NULL) AND start_token <= ? AND end_token >= ?))',
        whereArgs: [
          item.verseRef,
          item.startWord,
          item.endWord,
          item.startWord,
          item.startWord,
          item.endToken,
          item.startToken,
        ],
      );
      batch.insert('highlights', {
        'group_id': groupId,
        'verse_ref': item.verseRef,
        'start_token': item.startToken,
        'end_token': item.endToken,
        'start_word': item.startWord,
        'end_word': item.endWord,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<int> moveReviewHighlights({
    required String verseRef,
    required int fromGroup,
    required int toGroup,
  }) async {
    final db = await UserDatabase.instance.database;
    return db.update(
      'highlights',
      {'group_id': toGroup},
      where:
          'verse_ref = ? COLLATE NOCASE AND group_id = ? AND deleted_at IS NULL',
      whereArgs: [verseRef, fromGroup],
    );
  }

  Future<int> setReviewHighlightsTrash({
    required String verseRef,
    required int groupId,
    required String stamp,
    bool restore = false,
  }) async {
    final db = await UserDatabase.instance.database;
    return db.update(
      'highlights',
      {'deleted_at': restore ? null : stamp},
      where:
          'verse_ref = ? COLLATE NOCASE AND group_id = ? AND '
          'deleted_at ${restore ? '= ?' : 'IS NULL'}',
      whereArgs: [verseRef, groupId, if (restore) stamp],
    );
  }

  Future<void> removeHighlight(String verseRef) async {
    await removeHighlightsForVerseRefs([verseRef]);
  }

  Future<void> removeHighlightsForVerseRefs(List<String> verseRefs) async {
    if (verseRefs.isEmpty) return;
    final db = await UserDatabase.instance.database;
    final batch = db.batch();
    for (final verseRef in verseRefs) {
      batch.delete(
        'highlights',
        where:
            'verse_ref = ? AND deleted_at IS NULL AND start_token IS NULL AND end_token IS NULL',
        whereArgs: [verseRef],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<Map<String, VerseHighlightRecord>> loadHighlightsForVerseRefs(
    List<String> verseRefs,
  ) async {
    if (verseRefs.isEmpty) return const <String, VerseHighlightRecord>{};
    final db = await UserDatabase.instance.database;
    final placeholders = List.filled(verseRefs.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT h.id, h.group_id, h.verse_ref, g.color_hex
      FROM highlights h
      JOIN highlight_groups g ON g.id = h.group_id
      WHERE h.verse_ref IN ($placeholders)
        AND h.deleted_at IS NULL
        AND h.start_token IS NULL
        AND h.end_token IS NULL
      ORDER BY h.id ASC
      ''', verseRefs);
    final result = <String, VerseHighlightRecord>{};
    for (final row in rows) {
      final verseRef = row['verse_ref']?.toString() ?? '';
      if (verseRef.isEmpty || result.containsKey(verseRef)) continue;
      final groupIdValue = row['group_id'];
      final idValue = row['id'];
      if (groupIdValue == null || idValue == null) continue;
      result[verseRef] = VerseHighlightRecord(
        id: (idValue as num).toInt(),
        groupId: (groupIdValue as num).toInt(),
        verseRef: verseRef,
        colorHex: row['color_hex']?.toString() ?? '#E8DCC8',
      );
    }
    return result;
  }

  Future<Map<String, List<VerseHighlightRecord>>>
  loadHighlightRangesForVerseRefs(List<String> verseRefs) async {
    if (verseRefs.isEmpty) return const <String, List<VerseHighlightRecord>>{};
    final db = await UserDatabase.instance.database;
    final placeholders = List.filled(verseRefs.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT h.id, h.group_id, h.verse_ref, h.start_token, h.end_token, h.start_word, h.end_word, g.color_hex
      FROM highlights h
      JOIN highlight_groups g ON g.id = h.group_id
      WHERE h.verse_ref IN ($placeholders)
        AND h.deleted_at IS NULL
        AND h.start_token IS NOT NULL
        AND h.end_token IS NOT NULL
      ORDER BY h.id ASC
      ''', verseRefs);
    final result = <String, List<VerseHighlightRecord>>{};
    for (final row in rows) {
      final verseRef = row['verse_ref']?.toString() ?? '';
      if (verseRef.isEmpty) continue;
      final groupIdValue = row['group_id'];
      final idValue = row['id'];
      if (groupIdValue == null || idValue == null) continue;
      result
          .putIfAbsent(verseRef, () => <VerseHighlightRecord>[])
          .add(
            VerseHighlightRecord(
              id: (idValue as num).toInt(),
              groupId: (groupIdValue as num).toInt(),
              verseRef: verseRef,
              colorHex: row['color_hex']?.toString() ?? '#E8DCC8',
              startToken: (row['start_token'] as num?)?.toInt(),
              endToken: (row['end_token'] as num?)?.toInt(),
              startWord: (row['start_word'] as num?)?.toInt(),
              endWord: (row['end_word'] as num?)?.toInt(),
            ),
          );
    }
    return result;
  }

  Future<void> removeHighlightRanges(
    List<TokenHighlightSelection> selections,
  ) async {
    if (selections.isEmpty) return;
    final db = await UserDatabase.instance.database;
    final batch = db.batch();
    for (final item in selections) {
      if (item.startToken == null || item.endToken == null) {
        batch.delete(
          'highlights',
          where:
              'verse_ref = ? AND deleted_at IS NULL AND start_token IS NULL AND end_token IS NULL',
          whereArgs: [item.verseRef],
        );
        continue;
      }
      batch.delete(
        'highlights',
        where:
            'verse_ref = ? AND deleted_at IS NULL AND start_token IS NOT NULL AND end_token IS NOT NULL AND ((? IS NOT NULL AND start_word IS NOT NULL AND start_word <= ? AND end_word >= ?) OR ((? IS NULL OR start_word IS NULL) AND start_token <= ? AND end_token >= ?))',
        whereArgs: [
          item.verseRef,
          item.startWord,
          item.endWord,
          item.startWord,
          item.startWord,
          item.endToken,
          item.startToken,
        ],
      );
    }
    await batch.commit(noResult: true);
  }
}

class TokenHighlightSelection {
  const TokenHighlightSelection({
    required this.verseRef,
    this.startToken,
    this.endToken,
    this.startWord,
    this.endWord,
  });

  final String verseRef;
  final int? startToken;
  final int? endToken;
  final int? startWord;
  final int? endWord;
}
