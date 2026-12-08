import 'dart:convert';
import 'dart:io';
import '../bootstrap/publisher_content.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'bundled_library_catalog_update.dart';

/// Installs the signed APK's managed book resources before updating its catalog.
/// The separate study-list database is never opened here.
class BundledLibraryContent {
  static const manifestAsset = 'assets/bundled_library/manifest.json';

  static Future<int> ensure({
    required Database destination,
    required String libraryRoot,
    AssetBundle? assets,
    Set<String>? onlyItemIds,
    Set<String> excludeItemIds = const {},
    String manifestKey = manifestAsset,
  }) async {
    final bundle = assets ?? PublisherContent.instance;
    final manifest =
        jsonDecode(await bundle.loadString(manifestKey))
            as Map<String, dynamic>;
    final revision = manifest['revision'] as String;
    final allBooks = (manifest['books'] as List).cast<Map>();
    if (onlyItemIds != null &&
        (onlyItemIds.isEmpty ||
            !allBooks.map((b) => b['id']).toSet().containsAll(onlyItemIds))) {
      throw const FormatException('Unknown selected publisher book');
    }
    final books = allBooks
        .where(
          (book) =>
              !excludeItemIds.contains(book['id']) &&
              (onlyItemIds == null || onlyItemIds.contains(book['id'])),
        )
        .toList();
    final prefixes = [
      for (final book in books)
        if (book['resource_prefix'] is String)
          book['resource_prefix'] as String,
    ];
    final restrictResources = onlyItemIds != null || excludeItemIds.isNotEmpty;
    if (restrictResources && prefixes.length != books.length) {
      throw const FormatException(
        'Selected publisher book has no resource boundary',
      );
    }
    final ids = books.map((book) => book['id'] as String).toSet();
    if (revision.isEmpty || ids.isEmpty)
      throw const FormatException('Invalid bundled catalog manifest');
    final itemRevisions = <String, String>{
      for (final raw in books)
        raw['id'] as String: raw['revision'] as String? ?? revision,
    };
    final resources = <String, Map<String, dynamic>>{};
    final pending = <String, Map<String, dynamic>>{};
    for (final raw in manifest['resources'] as List) {
      final row = raw as Map<String, dynamic>;
      final relative = row['destination'] as String;
      if (restrictResources && !prefixes.any(relative.startsWith)) continue;
      // Bundles own only this subtree, never Databases, notes, or user imports.
      if (!relative.startsWith('Research/ManagedBundles/') ||
          p.isAbsolute(relative) ||
          relative.split(RegExp(r'[/\\]')).contains('..')) {
        throw const FormatException('Invalid managed resource destination');
      }
      final output = p.normalize(p.join(libraryRoot, relative));
      if (!p.isWithin(p.normalize(libraryRoot), output)) {
        throw const FormatException('Managed resource escapes library root');
      }
      if (resources.containsKey(output)) {
        throw const FormatException('Duplicate bundled resource destination');
      }
      resources[output] = row;
      final installed = File(output);
      if (await installed.exists() &&
          await installed.length() == row['bytes'] &&
          (await sha256.bind(installed.openRead()).first).toString() ==
              row['sha256']) {
        continue;
      }
      await _validatedResource(bundle, row);
      pending[output] = row;
    }
    // Validate source bytes for every missing or changed item before updating.
    for (final entry in pending.entries) {
      final file = File(entry.key);
      // Keep only one resource in memory; the illustrated BRHC source is large.
      await _installResource(bundle, entry.value, file);
    }
    // iOS can relocate the sandbox after an update. Restore only missing
    // publisher covers from the already validated resources, without replacing
    // a valid user cover or touching the book text and reading data.
    for (final raw in books) {
      final book = raw as Map<String, dynamic>;
      final relativeCover = book['cover_path'] as String?;
      if (relativeCover == null) continue;
      final cover = p.normalize(p.join(libraryRoot, relativeCover));
      if (!resources.containsKey(cover)) {
        throw const FormatException(
          'Managed cover is not a validated resource',
        );
      }
      final rows = await destination.query(
        'library_items',
        columns: ['cover_path'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [book['id']],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      final stored = rows.single['cover_path']?.toString() ?? '';
      if (stored.startsWith('assets/') ||
          (stored.isNotEmpty && File(stored).existsSync()) ||
          (stored == relativeCover && File(cover).existsSync())) {
        continue;
      }
      await destination.update(
        'library_items',
        {'cover_path': relativeCover},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [book['id']],
      );
    }
    final markerTable = await destination.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='bundled_library_updates'",
    );
    if (markerTable.isNotEmpty) {
      final rows = await destination.query('bundled_library_updates');
      if (ids.every(
        (id) => rows.any(
          (row) =>
              row['library_item_id'] == id &&
              row['revision'] == itemRevisions[id],
        ),
      ))
        return 0;
    }
    final catalogKey = manifest['catalog_asset'] as String;
    final publisherFile = assets == null
        ? PublisherContent.instance.installedFile(catalogKey)
        : null;
    Directory? stagedDirectory;
    File? stagedFile;
    Database? source;
    try {
      if (publisherFile == null) {
        if (Platform.isAndroid &&
            assets == null &&
            catalogKey == 'assets/bundled_library/catalog.db') {
          final stagedPath = await const MethodChannel(
            'studybible/publisher_assets',
          ).invokeMethod<String>('stageLibraryCatalog');
          if (stagedPath == null)
            throw const BundledLibraryPreparationException();
          stagedFile = File(stagedPath);
        } else {
          stagedDirectory = await Directory.systemTemp.createTemp(
            'studybible-content-',
          );
          stagedFile = File(p.join(stagedDirectory.path, 'catalog.db'));
          final data = await bundle.load(catalogKey);
          await stagedFile.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: true,
          );
        }
      }
      final file = publisherFile ?? stagedFile!;
      if ((await sha256.bind(file.openRead()).first).toString() !=
          manifest['catalog_sha256']) {
        throw const FormatException('Bundled catalog failed integrity check');
      }
      source = await openReadOnlyDatabase(file.path, singleInstance: false);
      return await BundledLibraryCatalogUpdate.apply(
        destination: destination,
        source: source,
        managedItemIds: ids,
        revision: revision,
        itemRevisions: itemRevisions,
        resourceRoot: libraryRoot,
      );
    } finally {
      await source?.close();
      if (stagedDirectory != null) {
        await stagedDirectory.delete(recursive: true);
      } else if (stagedFile != null && await stagedFile.exists()) {
        await stagedFile.delete();
      }
    }
  }

  /// An optional shelf can contain hundreds of megabytes in one illustrated
  /// EPUB. Verify and copy its downloaded file without reading it into memory.
  static Future<({File? source, List<int>? bytes})> _validatedResource(
    AssetBundle bundle,
    Map<String, dynamic> row,
  ) async {
    final asset = row['asset'] as String;
    final source = bundle is PublisherContent
        ? bundle.installedFile(asset)
        : null;
    if (source != null) {
      if (await source.length() != row['bytes'] ||
          (await sha256.bind(source.openRead()).first).toString() !=
              row['sha256']) {
        throw const FormatException(
          'Bundled book resource failed integrity check',
        );
      }
      return (source: source, bytes: null);
    }
    final data = await bundle.load(asset);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (bytes.length != row['bytes'] ||
        sha256.convert(bytes).toString() != row['sha256']) {
      throw const FormatException(
        'Bundled book resource failed integrity check',
      );
    }
    return (source: null, bytes: bytes);
  }

  static Future<void> _installResource(
    AssetBundle bundle,
    Map<String, dynamic> row,
    File destination,
  ) async {
    final resource = await _validatedResource(bundle, row);
    await destination.parent.create(recursive: true);
    final temporary = File('${destination.path}.installing');
    if (resource.source case final source?) {
      await source.copy(temporary.path);
      if ((await sha256.bind(temporary.openRead()).first).toString() !=
          row['sha256']) {
        await temporary.delete();
        throw const FormatException(
          'Bundled resource changed after validation',
        );
      }
    } else {
      await temporary.writeAsBytes(resource.bytes!, flush: true);
    }
    await temporary.rename(destination.path);
  }
}

class BundledLibraryPreparationException implements Exception {
  const BundledLibraryPreparationException();
  @override
  String toString() =>
      'The included books could not be prepared. Please retry library setup.';
}
