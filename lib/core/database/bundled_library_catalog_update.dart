import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../features/library/data/library_reader_cover_profile.dart';
import 'library_asset_blob.dart';

/// Updates only publisher-managed book content. Reading data and annotations
/// remain in place; this service never receives or opens the study-list DB.
class BundledLibraryCatalogUpdate {
  // Both IDs were shipped for the same signed 1901 EPUB. The earlier
  // Android edition keeps its owner ID so notes and bookmarks stay attached.
  static const storyOfDanielId =
      'library_item_research_importedpioneeregwepubs_'
      'library_item_research_pioneer_stephen_n_haskell_the_story_of_daniel_the_prophet_epub';
  static const legacyStoryOfDanielId =
      'library_item_research_pioneer_stephen_n_haskell_the_story_of_daniel_the_prophet';
  static const storyOfDanielHash =
      '34c70889e0e7827b6d0aa69d6307d8a45ddea594d63cb35684d47afed2dba13b';

  static const contentTables = <String>[
    'library_text_blocks',
    'library_navigation_items',
    'library_links',
    'elibrary_ref_index',
    'library_document_sections',
    'library_document_blocks',
    'library_block_source_map',
    'library_document_navigation',
    'library_document_conversion',
    'library_research_index_conversion',
    'library_document_asset_sets',
    'library_document_assets',
  ];

  static Future<int> apply({
    required Database destination,
    required Database source,
    required Set<String> managedItemIds,
    required String revision,
    Map<String, String> itemRevisions = const {},
    String? resourceRoot,
  }) async {
    if (revision.trim().isEmpty ||
        managedItemIds.isEmpty ||
        managedItemIds.any((id) => id.trim().isEmpty)) {
      throw const FormatException(
        'A content revision and managed book IDs are required',
      );
    }
    final items = <String, Map<String, Object?>>{};
    final rowsByItem = <String, Map<String, List<Map<String, Object?>>>>{};
    final blobHashes = <String>{};
    final sourceHashes = <String>{};
    final witnesses = <String, List<Map<String, Object?>>>{};
    // Fully validate the donor before beginning any destination mutation.
    for (final id in managedItemIds) {
      final rows = await source.query(
        'library_items',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.length != 1) throw FormatException('Missing bundled book: $id');
      items[id] = Map<String, Object?>.of(rows.single);
      if (items[id]!['deleted_at'] != null)
        throw FormatException('Bundled book is marked deleted: $id');
      final content = <String, List<Map<String, Object?>>>{};
      for (final table in contentTables) {
        content[table] = await source.query(
          table,
          where: 'library_item_id = ?',
          whereArgs: [id],
        );
      }
      if (content['library_text_blocks']!.isEmpty &&
          content['library_document_blocks']!.isEmpty) {
        throw FormatException('Bundled book has no readable text: $id');
      }
      for (final asset in content['library_document_assets']!) {
        final hash = asset['asset_sha256'] as String;
        if (blobHashes.contains(hash)) continue;
        final blob = await readLibraryAssetBlob(source, hash);
        if (blob == null) throw FormatException('Missing bundled image: $hash');
        final data = blob['data'] as List<int>;
        if (blob['byte_length'] != data.length ||
            sha256.convert(data).toString() != hash) {
          throw const FormatException('Bundled image integrity check failed');
        }
        blobHashes.add(hash);
      }
      for (final conversion in content['library_document_conversion']!) {
        if (conversion['status'] != 'complete' ||
            content['library_document_blocks']!.isEmpty) {
          throw FormatException('Incomplete bundled document: $id');
        }
        final hash = conversion['source_hash']?.toString();
        if (hash != null && hash.isNotEmpty) sourceHashes.add(hash);
      }
      rowsByItem[id] = content;
    }
    for (final table in [
      'library_source_reference_map',
      'library_source_page_profiles',
    ]) {
      witnesses[table] = [];
      for (final hash in sourceHashes) {
        witnesses[table]!.addAll(
          await source.query(
            table,
            where: 'source_hash = ?',
            whereArgs: [hash],
          ),
        );
      }
    }
    return destination.transaction((txn) async {
      await txn.execute(
        'CREATE TABLE IF NOT EXISTS bundled_library_updates ('
        'library_item_id TEXT PRIMARY KEY, revision TEXT NOT NULL)',
      );
      var changed = 0;
      // Validate first, then stream image blobs once. Keeping every full-size
      // historical illustration in a map multiplies peak mobile memory.
      for (final hash in blobHashes) {
        final present = await txn.query(
          'library_asset_blobs',
          columns: ['sha256'],
          where: 'sha256=?',
          whereArgs: [hash],
          limit: 1,
        );
        if (present.isNotEmpty) continue;
        final blob = await readLibraryAssetBlob(source, hash);
        if (blob == null) throw FormatException('Missing bundled image: $hash');
        await txn.insert(
          'library_asset_blobs',
          blob,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final entry in witnesses.entries) {
        for (final row in entry.value) {
          await txn.insert(
            entry.key,
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      for (final id in managedItemIds) {
        final itemRevision = itemRevisions[id] ?? revision;
        if (itemRevision.trim().isEmpty) {
          throw const FormatException('Empty managed book revision');
        }
        final installed = await txn.query(
          'bundled_library_updates',
          where: 'library_item_id = ?',
          whereArgs: [id],
        );
        if (installed.isNotEmpty &&
            installed.single['revision'] == itemRevision)
          continue;
        var installedId = id;
        var existing = await txn.query(
          'library_items',
          where: 'id = ?',
          whereArgs: [installedId],
        );
        if (existing.isEmpty &&
            id == storyOfDanielId &&
            items[id]!['file_hash'] == storyOfDanielHash) {
          final legacy = await txn.query(
            'library_items',
            where: 'id = ? AND file_hash = ?',
            whereArgs: [legacyStoryOfDanielId, storyOfDanielHash],
          );
          if (legacy.isNotEmpty) {
            installedId = legacyStoryOfDanielId;
            existing = legacy;
          }
        }
        // A new bundle is not permission to restore a book the user removed.
        if (existing.isNotEmpty && existing.single['deleted_at'] != null)
          continue;
        final item = Map<String, Object?>.of(items[id]!);
        item['id'] = installedId;
        final cover = item['cover_path']?.toString() ?? '';
        if (resourceRoot != null &&
            cover.startsWith('Research/ManagedBundles/')) {
          item['cover_path'] = p.join(resourceRoot, cover);
        }
        final replacingStepsEdition =
            libraryUsesSourceBoundStepsRecording(
              item['file_hash'] as String?,
            ) &&
            existing.isNotEmpty &&
            (existing.single['file_hash'] == stepsToChristPublisherSourceHash ||
                libraryUsesSourceBoundStepsRecording(
                  existing.single['file_hash'] as String?,
                ));
        if (existing.isNotEmpty) {
          for (final field in ['last_opened', 'date_added', 'created_at']) {
            item[field] = existing.single[field];
          }
          // Reading anchors are portable identities; paragraph numbers are not.
          // Resolve the saved block in the incoming edition before replacing
          // publisher content. Unrelated study data is never opened here.
          final saved = existing.single;
          if (saved['last_opened'] != null) {
            final anchor = saved['anchor_id']?.toString() ?? '';
            final incoming = rowsByItem[id]!['library_document_blocks']!;
            final matches = anchor.startsWith('canonical:')
                ? incoming.where((block) => block['id'] == anchor.substring(10))
                : const <Map<String, Object?>>[];
            if (matches.length == 1) {
              final block = matches.single;
              item['anchor_id'] = anchor;
              item['paragraph_index'] = block['display_order'];
              item['epub_href'] = block['source_href'];
            } else if (replacingStepsEdition ||
                (saved['file_hash'] != null &&
                    saved['file_hash'] == item['file_hash'])) {
              for (final field in [
                'epub_href',
                'epub_cfi',
                'anchor_id',
                'spine_index',
                'paragraph_index',
              ]) {
                item[field] = saved[field];
              }
            }
          }
          // UPDATE, never REPLACE: replacing the parent can cascade into notes.
          await txn.update(
            'library_items',
            item,
            where: 'id = ?',
            whereArgs: [installedId],
          );
        } else {
          await txn.insert('library_items', item);
        }
        // Child-first removal preserves foreign-key correctness.
        for (final table in [
          'library_document_assets',
          'library_document_asset_sets',
          'library_document_navigation',
          'library_block_source_map',
          'library_document_blocks',
          'library_document_sections',
          'library_document_conversion',
          'library_research_index_conversion',
          'library_links',
          'library_navigation_items',
          'library_text_blocks',
          'elibrary_ref_index',
        ]) {
          await txn.delete(
            table,
            where:
                table == 'library_links' &&
                    (installedId != id || replacingStepsEdition)
                ? "library_item_id = ? AND created_by = 'epub_indexer'"
                : 'library_item_id = ?',
            whereArgs: [installedId],
          );
        }
        for (final table in contentTables) {
          final rows = rowsByItem[id]![table]!;
          for (var start = 0; start < rows.length; start += 256) {
            final batch = txn.batch();
            for (final sourceRow in rows.skip(start).take(256)) {
              final row = Map<String, Object?>.of(sourceRow);
              row['library_item_id'] = installedId;
              // Integer IDs are local allocation details, not portable IDs.
              if (table == 'library_text_blocks' ||
                  table == 'elibrary_ref_index') {
                row.remove('id');
              }
              batch.insert(table, row);
            }
            await batch.commit(noResult: true);
          }
        }
        await txn.insert('bundled_library_updates', {
          'library_item_id': id,
          'revision': itemRevision,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        changed++;
      }
      return changed;
    });
  }
}
