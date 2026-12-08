import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/bootstrap/publisher_content.dart';
import '../../../core/database/bundled_library_catalog_update.dart';
import '../../../core/database/bundled_library_content.dart';
import 'top_shelf_downloads.dart';

/// Offers each publisher-selected book once, preserving user shelf order and
/// leaving a removed publisher shortcut off the shelf on later loads.
class PublisherTopShelf {
  static const _shelfKey = 'elibrary_top_shelf_v1';
  static const _offeredKey = 'elibrary_publisher_shelf_offered_v1';

  static Future<void> offer(
    Database db,
    Set<String> available, {
    AssetBundle? assets,
  }) async {
    final bundle = assets ?? PublisherContent.instance;
    final waitForShelf =
        bundle is PublisherContent &&
        bundle.curatedTopShelf &&
        !bundle.optionalReady;
    final list = waitForShelf ? const <String>[] : await _bundledShelf(bundle);
    final pilotCopies = (await TopShelfDownloads.installedLibraryItemIds())
        .toSet();
    final offeredNow = list
        .map(
          (id) =>
              id == BundledLibraryCatalogUpdate.storyOfDanielId &&
                  !available.contains(id)
              ? BundledLibraryCatalogUpdate.legacyStoryOfDanielId
              : id,
        )
        .where(available.contains)
        .toSet();
    if (offeredNow.isEmpty && pilotCopies.isEmpty) return;

    await db.transaction((txn) => _updateShelf(txn, offeredNow, pilotCopies));
  }

  static Future<void> _updateShelf(
    Transaction txn,
    Set<String> offeredNow,
    Set<String> pilotCopies,
  ) async {
    final rows = await txn.query(
      'app_settings',
      columns: const ['key', 'value'],
      where: 'key IN (?, ?)',
      whereArgs: [_shelfKey, _offeredKey],
    );
    final settings = {
      for (final row in rows) row['key']: row['value'] as String?,
    };
    final shelf = _readIds(settings[_shelfKey]);
    final offered = _readIds(settings[_offeredKey]);
    if (shelf == null || offered == null) return;
    final retiredPilotCopies = pilotCopies
        .intersection(offered)
        .difference(offeredNow);
    final newlyOffered = offeredNow.difference(offered);
    if (newlyOffered.isEmpty && retiredPilotCopies.isEmpty) return;

    final installedShelf = shelf.difference(retiredPilotCopies);
    final updatedShelf = {...installedShelf, ...newlyOffered};
    if (retiredPilotCopies.any(shelf.contains) ||
        updatedShelf.length != shelf.length) {
      await txn.insert('app_settings', {
        'key': _shelfKey,
        'value': jsonEncode(updatedShelf.toList()),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    if (newlyOffered.isNotEmpty) {
      await txn.insert('app_settings', {
        'key': _offeredKey,
        'value': jsonEncode({...offered, ...newlyOffered}.toList()),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  static Future<List<String>> _bundledShelf(AssetBundle assets) async {
    try {
      final source = await assets.loadString(
        BundledLibraryContent.manifestAsset,
      );
      if (jsonDecode(source) case {'top_shelf': final List shelf}) {
        return shelf.whereType<String>().where((id) => id.isNotEmpty).toList();
      }
    } on FlutterError {
      // Older and library-free builds have no publisher shelf to offer.
    } on FormatException {
      // Ignore an invalid optional shelf manifest.
    }
    return const [];
  }

  static Set<String>? _readIds(String? value) {
    if (value == null) return <String>{};
    try {
      final parsed = jsonDecode(value);
      if (parsed is List && parsed.every((id) => id is String)) {
        return parsed.cast<String>().toSet();
      }
    } on FormatException {
      // Preserve a saved setting that this version cannot read.
    }
    return null;
  }
}
