import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Matches the source identity of a readable edition already in the library.
/// Titles and a user's Top Shelf choices do not identify an edition.
class InstalledLibraryEditions {
  const InstalledLibraryEditions(this.db);

  final Database db;

  // Verified pairings between the publisher's curated IDs and the archive
  // manifest's author identifiers and edition codes. DAR1909 is distinct.
  static const _pioneerCuratedIds = <(String, String), String>{
    ('adventist-pioneer-authors-uriah-smith', 'DAR'):
        'library_item_research_pioneer_uriah_smith_DAR_US',
    ('adventist-pioneer-authors-uriah-smith', 'FP1872'):
        'library_item_research_pioneer_james_white_FP187',
  };

  Future<Map<String, ({String path, String? hash, int size})>> egwEpubs(
    String rootPath,
  ) async {
    final rows = await db.rawQuery('''
      SELECT li.source_work_id, li.relative_path, li.file_hash, li.file_size,
             $_canonicalIsReadable AS canonical_ready
      FROM library_items li
      WHERE $_activeItem
        AND li.source_type = 'official_download'
        AND li.file_format = 'epub'
        AND li.source_work_id IS NOT NULL
      ORDER BY CASE WHEN li.relative_path LIKE 'Research/ManagedBundles/%'
                    THEN 0 ELSE 1 END
    ''');
    final copies = <String, ({String path, String? hash, int size})>{};
    for (final row in rows) {
      final code = row['source_work_id']?.toString().trim().toUpperCase() ?? '';
      final path = row['relative_path']?.toString() ?? '';
      if (code.isEmpty || path.isEmpty || copies.containsKey(code)) continue;
      final recordedSize = (row['file_size'] as num?)?.toInt() ?? 0;
      final hash = row['file_hash']?.toString();
      if (row['canonical_ready'] != 1) {
        final filePath = p.normalize(p.join(rootPath, path));
        if (!p.isWithin(rootPath, filePath) ||
            recordedSize <= 0 ||
            hash == null) {
          continue;
        }
        final file = File(filePath);
        try {
          final stat = await file.stat();
          if (stat.type != FileSystemEntityType.file ||
              stat.size != recordedSize) {
            continue;
          }
          final digest = await sha256.bind(file.openRead()).first;
          if (digest.toString() != hash) continue;
        } on FileSystemException {
          continue;
        }
      }
      copies[code] = (path: path, hash: hash, size: recordedSize);
    }
    return copies;
  }

  Future<bool> hasCuratedPioneerEdition({
    required String authorIdentifier,
    required String editionCode,
  }) async {
    final itemId = _pioneerCuratedIds[(authorIdentifier, editionCode)];
    if (itemId == null) return false;
    final rows = await db.rawQuery(
      '''
      SELECT 1
      FROM library_items li
      WHERE li.id = ? AND $_activeItem
        AND ($_canonicalIsReadable OR EXISTS (
          SELECT 1 FROM library_text_blocks b
          WHERE b.library_item_id = li.id AND TRIM(b.plain_text) <> ''
        ))
      LIMIT 1
    ''',
      [itemId],
    );
    return rows.isNotEmpty;
  }

  static const _activeItem = '''
    li.deleted_at IS NULL AND COALESCE(li.is_missing, 0) = 0
    AND COALESCE(li.index_status, '') <> 'needs_attention'
  ''';

  static const _canonicalIsReadable = '''
    EXISTS (
      SELECT 1 FROM library_document_conversion c
      WHERE c.library_item_id = li.id AND c.status = 'complete'
    ) AND EXISTS (
      SELECT 1 FROM library_document_blocks b WHERE b.library_item_id = li.id
    )
  ''';
}
