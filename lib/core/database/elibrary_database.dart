import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/services.dart' show rootBundle;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../bootstrap/sandbox_bootstrap.dart';
import '../bootstrap/library_root_service.dart';
import '../bootstrap/bundled_content_platform.dart';
import 'elibrary_schema.dart';
import 'bundled_library_content.dart';
import 'elibrary_publisher_text_corrections.dart';
import 'steps_publisher_content.dart';
import '../bootstrap/publisher_content.dart';

const bool kLogKnownELibrarySqfliteFalsePositives = false;

class ELibraryDatabase {
  ELibraryDatabase._();

  static const _bundledAssetPath = 'assets/databases/eLibrary.db';

  static final ELibraryDatabase instance = ELibraryDatabase._();

  Database? _database;
  Future<Database>? _opening;

  Future<Database> get database async {
    SandboxBootstrap.ensureSqfliteInitializedOnce();
    if (_database != null) {
      return _database!;
    }
    _opening ??= _openDatabase();
    try {
      _database = await _opening!;
      _opening = null;
      return _database!;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<void> close() async {
    final database = _database;
    _database = null;
    _opening = null;
    if (database != null) {
      await database.close();
    }
  }

  Future<Database> _openDatabase() async {
    final dbPath = await _ensureWritableDatabasePath();
    final db = await openDatabase(
      dbPath,
      version: 1,
      onConfigure: (database) async {
        await _executePragmaNonFatal(
          database,
          label: 'eLibrary.db',
          actionLabel: 'enabling WAL',
          sql: 'PRAGMA journal_mode=WAL',
          returnsRows: true,
        );
        await _executePragmaNonFatal(
          database,
          label: 'eLibrary.db',
          actionLabel: 'setting busy_timeout',
          sql: 'PRAGMA busy_timeout = 5000',
          returnsRows: true,
        );
      },
      onCreate: (database, version) async {
        await ELibrarySchema.ensure(database);
      },
      onOpen: (database) async {
        await ELibrarySchema.ensure(database);
      },
    );
    if (bundledContentEnabled && !PublisherContent.instance.optionalMode) {
      final parent = p.dirname(dbPath);
      final libraryRoot = p.basename(parent) == 'Databases'
          ? p.dirname(parent)
          : parent;
      try {
        final correctedSteps =
            Platform.isAndroid &&
            const bool.fromEnvironment('STUDYBIBLE_STEPS_CONTENT_UPDATE') &&
            await StepsPublisherContent.install(db, libraryRoot);
        await BundledLibraryContent.ensure(
          destination: db,
          libraryRoot: libraryRoot,
          excludeItemIds: correctedSteps ? {StepsPublisherContent.itemId} : {},
        );
        // An early startup lookup can predate creation of the book resources.
        LibraryRootService.instance.invalidateCachedSelection();
      } catch (error, stack) {
        debugPrint('Bundled library preparation failed: $error');
        await db.close();
        Error.throwWithStackTrace(
          const BundledLibraryPreparationException(),
          stack,
        );
      }
    }
    await ELibraryPublisherTextCorrections.apply(db);
    if (!bundledContentEnabled && !PublisherContent.instance.optionalMode) {
      final parent = p.dirname(dbPath);
      final libraryRoot = p.basename(parent) == 'Databases'
          ? p.dirname(parent)
          : parent;
      try {
        await BundledLibraryContent.ensure(
          destination: db,
          libraryRoot: libraryRoot,
          onlyItemIds: {'library_item_publisher_lof_complete_2017'},
        );
      } catch (error) {
        // A failed optional delivery must not block the existing desktop library.
        debugPrint('Lessons reading edition preparation deferred: $error');
      }
    }
    // Desktop optional delivery may have just added the affected edition.
    await ELibraryPublisherTextCorrections.apply(db);
    return db;
  }

  Future<int> installOptionalPublisherLibrary() async {
    final bundle = PublisherContent.instance;
    if (!bundle.optionalMode) return 0;
    final db = await database;
    if (bundle.curatedTopShelf) return _installCuratedTopShelf(db);
    final manifest =
        jsonDecode(await bundle.loadString(BundledLibraryContent.manifestAsset))
            as Map;
    final books = (manifest['books'] as List).cast<Map>();
    final existing = (await db.query(
      'library_items',
      columns: ['id'],
    )).map((r) => r['id']).toSet();
    final missing = books
        .map((r) => r['id'] as String)
        .where((id) => !existing.contains(id))
        .toSet();
    if (missing.isEmpty) return 0;
    final parent = p.dirname(db.path);
    final libraryRoot = p.basename(parent) == 'Databases'
        ? p.dirname(parent)
        : parent;
    final count = await BundledLibraryContent.ensure(
      destination: db,
      libraryRoot: libraryRoot,
      onlyItemIds: missing,
    );
    LibraryRootService.instance.invalidateCachedSelection();
    return count;
  }

  Future<int> _installCuratedTopShelf(Database db) async {
    final parent = p.dirname(db.path);
    final root = p.basename(parent) == 'Databases' ? p.dirname(parent) : parent;
    if (!await StepsPublisherContent.install(db, root)) {
      throw const FormatException(
        'The curated Steps to Christ edition could not be prepared',
      );
    }
    final count = await BundledLibraryContent.ensure(
      destination: db,
      libraryRoot: root,
    );
    LibraryRootService.instance.invalidateCachedSelection();
    return count;
  }

  static Future<void> _executePragmaNonFatal(
    Database database, {
    required String label,
    required String actionLabel,
    required String sql,
    bool returnsRows = false,
  }) async {
    try {
      if (returnsRows) {
        await database.rawQuery(sql);
      } else {
        await database.execute(sql);
      }
      debugPrint('ELibraryDatabase[$label]: $actionLabel succeeded.');
    } on DatabaseException catch (error) {
      if (_isKnownWalFalsePositive(error)) {
        if (kLogKnownELibrarySqfliteFalsePositives) {
          debugPrint(
            'ELibraryDatabase[$label]: ignoring known sqflite false-positive '
            'while $actionLabel: $error',
          );
        }
        return;
      }
      rethrow;
    }
  }

  static bool _isKnownWalFalsePositive(DatabaseException error) {
    final message = error.toString();
    return message.contains('not an error') &&
        (message.contains('SqfliteDarwinDatabase') ||
            message.contains('SqfliteDatabase'));
  }

  Future<String> _ensureWritableDatabasePath() async {
    final writablePath = await SandboxBootstrap.eLibraryDatabasePath();
    final writableFile = File(writablePath);
    writableFile.parent.createSync(recursive: true);
    if (writableFile.existsSync()) {
      debugPrint(
        'Library bootstrap: existing persistent library found — reuse '
        '($writablePath).',
      );
    } else if (PublisherContent.instance.coreOnly) {
      // The optional-download build starts with an empty library.
      writableFile.createSync(recursive: true);
    } else {
      debugPrint(
        'Library bootstrap: persistent library missing — initializing '
        '$writablePath from bundled seed ($_bundledAssetPath).',
      );
      final copied = await _copyBundledAsset(writableFile);
      if (!copied) {
        debugPrint(
          'ELibraryDatabase: asset copy failed; creating empty schema at $writablePath.',
        );
        writableFile.createSync(recursive: true);
      } else {
        debugPrint(
          'ELibraryDatabase: asset copied successfully to $writablePath.',
        );
      }
    }
    return writablePath;
  }

  static Future<bool> _copyBundledAsset(File destination) async {
    try {
      final bytes = await rootBundle.load(_bundledAssetPath);
      final assetBytes = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      if (assetBytes.isEmpty) return false;
      destination.writeAsBytesSync(assetBytes, flush: true);
      return true;
    } catch (error) {
      debugPrint(
        'ELibraryDatabase: bundled eLibrary asset unavailable; '
        'creating a fresh schema instead. $error',
      );
      return false;
    }
  }
}
