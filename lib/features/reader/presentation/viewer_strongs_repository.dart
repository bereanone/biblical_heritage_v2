import 'dart:convert';

import '../../../core/database/study_bible_database.dart';
import 'viewer_strongs_models.dart';

/// Prefer a unique content word while keeping ambiguous or missing mappings
/// in the source chooser. This never drops alternate mapped entries.
String? selectPrimaryStrongsSource(List<ViewerStrongsEntry?> entries) {
  if (entries.any((entry) => entry == null)) return null;
  final substantive = entries.where((entry) {
    final pos = entry!.partOfSpeech.toLowerCase();
    return pos.startsWith('noun') ||
        pos.startsWith('proper noun') ||
        pos.startsWith('verb') ||
        pos == 'adjective' ||
        pos == 'substantive';
  }).toList();
  return substantive.length == 1 ? substantive.single!.strongsId : null;
}

class ViewerStrongsRepository {
  const ViewerStrongsRepository();

  Future<ViewerAbbottSmithEntry?> loadAbbottSmithEntry(String strongsId) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null || !canonical.startsWith('G')) return null;
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.query(
      'lexicon_entries',
      columns: ['payload'],
      where: 'source_code = ? AND strongs_canonical = ?',
      whereArgs: ['abbott_smith', canonical],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final data =
        jsonDecode(rows.first['payload'] as String) as Map<String, dynamic>;
    return ViewerAbbottSmithEntry(
      senses: [
        for (final item in data['senses'] as List<dynamic>)
          ViewerLexiconSense(
            number: (item as Map<String, dynamic>)['number'] as String,
            parts: _lexiconParts(item['parts']),
          ),
      ],
      related: [
        for (final item in data['related'] as List<dynamic>)
          _lexiconParts(item),
      ],
    );
  }

  Future<ViewerBdbEntry?> loadBdbEntry(String strongsId) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null || !canonical.startsWith('H')) return null;
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.query(
      'lexicon_entries',
      columns: ['article_id', 'payload'],
      where: 'source_code = ? AND strongs_canonical = ?',
      whereArgs: ['bdb', canonical],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final payload =
        jsonDecode(rows.first['payload'] as String) as Map<String, dynamic>;
    final articles = payload['articles'] as List<dynamic>? ?? const [];
    if (articles.isNotEmpty) {
      final primary = articles.first as Map<String, dynamic>;
      return ViewerBdbEntry(
        text: primary['text'] as String,
        articleId: primary['article_id'] as String,
        parts: _lexiconParts(primary['parts']),
        additionalArticles: [
          for (final article in articles.skip(1).cast<Map<String, dynamic>>())
            ViewerBdbEntry(
              text: article['text'] as String,
              articleId: article['article_id'] as String,
              parts: _lexiconParts(article['parts']),
            ),
        ],
      );
    }
    return ViewerBdbEntry(
      text: payload['text']?.toString() ?? '',
      articleId: rows.first['article_id']?.toString() ?? '',
    );
  }

  Future<ViewerStrongHebrewEntry?> loadStrongHebrewEntry(
    String strongsId,
  ) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null || !canonical.startsWith('H')) return null;
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.query(
      'lexicon_entries',
      columns: ['payload'],
      where: 'source_code = ? AND strongs_canonical = ?',
      whereArgs: ['strong_hebrew', canonical],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final data =
        jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>;
    return ViewerStrongHebrewEntry(
      definition: data['definition'] as String,
      renderings: data['renderings'] as String,
      origin: data['origin'] as String,
    );
  }

  Future<String?> loadMorphologyTag({
    required int blockId,
    required int mappedTokenIndex,
  }) async {
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.query(
      'bible_tokens',
      columns: ['morphology_tag'],
      where: 'block_id = ? AND verse_index = ?',
      whereArgs: [blockId, mappedTokenIndex - 1],
      limit: 1,
    );
    final tag = rows.isEmpty
        ? ''
        : rows.first['morphology_tag']?.toString().trim() ?? '';
    return tag.isEmpty ? null : tag;
  }

  Future<List<ViewerVerseWord>> loadVerseWords({
    required int blockId,
    required int phraseIndex,
    required String strongsId,
  }) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null) return const [];
    final hebrew = canonical.startsWith('H');
    final source = hebrew ? 'hebrew' : 'greek';
    final verseKey = hebrew ? 'source_id' : 'block_id';
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.rawQuery(
      '''
      SELECT word.form, word.grammar, ${hebrew ? 'word.reading' : 'NULL'} AS reading
      FROM ${source}_phrase_words link
      JOIN ${source}_words word
        ON word.$verseKey = link.$verseKey AND word.word_index = link.word_index
      WHERE link.block_id = ? AND link.phrase_index = ? AND link.strongs_number = ?
      ORDER BY word.word_index
      ''',
      [blockId, phraseIndex, int.parse(canonical.substring(1))],
    );
    return [
      for (final row in rows)
        (
          form: row['form'] as String,
          grammar: row['grammar'] as String,
          reading: row['reading'] as String?,
        ),
    ];
  }

  Future<ViewerStrongsEntry?> loadEntry(String strongsId) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null) return null;

    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.query(
      'strongs_dictionary',
      columns: [
        'strongs_canonical',
        'language',
        'lemma',
        'transliteration',
        'pronunciation',
        'part_of_speech',
        'short_definition',
      ],
      where: 'strongs_canonical = ? OR strongs_number = ?',
      whereArgs: [canonical, canonical],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    return _entryFromRow(rows.first, canonical);
  }

  Future<List<ViewerStrongsEntry>> searchNumbers({
    required String language,
    required String digits,
    int limit = 24,
  }) async {
    final prefix = digits.trim().replaceFirst(RegExp(r'^0+'), '');
    if ((language != 'G' && language != 'H') ||
        !RegExp(r'^\d{1,4}$').hasMatch(prefix) ||
        limit <= 0) {
      return const [];
    }

    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.rawQuery(
      '''
      SELECT strongs_canonical, language, lemma, transliteration, pronunciation,
             part_of_speech, short_definition
      FROM strongs_dictionary
      WHERE language = ? AND ltrim(substr(strongs_canonical, 2), '0') LIKE ?
      ORDER BY strongs_canonical
      LIMIT ?
      ''',
      [language, '$prefix%', limit],
    );
    return [
      for (final row in rows) _entryFromRow(row, row['strongs_canonical'] as String),
    ];
  }

  ViewerStrongsEntry _entryFromRow(Map<String, Object?> row, String canonical) {
    return ViewerStrongsEntry(
      strongsId: row['strongs_canonical']?.toString().trim().isNotEmpty == true
          ? row['strongs_canonical']!.toString().trim()
          : canonical,
      language: row['language']?.toString().trim() ?? '',
      lemma: row['lemma']?.toString().trim() ?? '',
      transliteration: row['transliteration']?.toString().trim() ?? '',
      pronunciation: row['pronunciation']?.toString().trim() ?? '',
      partOfSpeech: row['part_of_speech']?.toString().trim() ?? '',
      shortDefinition: row['short_definition']?.toString().trim() ?? '',
    );
  }

  Future<List<ViewerStrongsOccurrence>> loadOccurrences(
    String strongsId,
  ) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null) return const <ViewerStrongsOccurrence>[];

    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.rawQuery(
      '''
      SELECT
        bb.id AS block_id,
        bb.book_number AS book_number,
        COALESCE(b.book_name, 'Book ' || bb.book_number) AS book_name,
        bb.chapter AS chapter,
        bb.block_index AS verse,
        COALESCE(bb.html, '') AS html,
        COALESCE(bb.plain_text, '') AS plain_text
      FROM bible_tokens bt
      JOIN bible_blocks bb ON bb.id = bt.block_id
      LEFT JOIN books b ON b.book_number = bb.book_number
      WHERE COALESCE(bt.strongs_canonical, bt.strongs_number, '') = ?
      GROUP BY bb.id, b.book_name, bb.chapter, bb.block_index, bb.html, bb.plain_text
      ORDER BY bb.book_number, bb.chapter, bb.block_index
      ''',
      [canonical],
    );

    return rows
        .map(
          (row) => ViewerStrongsOccurrence(
            blockId: (row['block_id'] as num?)?.toInt() ?? 0,
            bookNumber: (row['book_number'] as num?)?.toInt() ?? 0,
            bookName: row['book_name']?.toString() ?? 'Bible',
            chapter: (row['chapter'] as num?)?.toInt() ?? 1,
            verse: (row['verse'] as num?)?.toInt() ?? 1,
            html: row['html']?.toString() ?? '',
            text: row['plain_text']?.toString() ?? '',
          ),
        )
        .where((row) => row.blockId > 0)
        .toList(growable: false);
  }

  Future<int> loadOccurrenceCount(String strongsId) async {
    final canonical = normalizeStrongsCanonical(strongsId);
    if (canonical == null) return 0;
    final db = await StudyBibleDatabase.instance.bible;
    final rows = await db.rawQuery(
      '''
      SELECT COUNT(DISTINCT block_id) AS verse_count
      FROM bible_tokens
      WHERE COALESCE(strongs_canonical, strongs_number, '') = ?
      ''',
      [canonical],
    );
    return (rows.firstOrNull?['verse_count'] as num?)?.toInt() ?? 0;
  }
}

List<ViewerLexiconPart> _lexiconParts(Object? raw) => [
  for (final item in (raw as List<dynamic>? ?? const []))
    ViewerLexiconPart(
      (item as Map<String, dynamic>)['text'] as String,
      blockId: item['block_id'] as int?,
    ),
];

String? normalizeStrongsCanonical(String? raw) {
  final value = raw?.trim().toUpperCase() ?? '';
  if (value.isEmpty) return null;

  final match = RegExp(r'^([GH])\s*0*(\d+)$').firstMatch(value);
  if (match == null) return null;

  final prefix = match.group(1)!;
  final digits = match.group(2)!;
  return '$prefix${digits.padLeft(4, '0')}';
}
