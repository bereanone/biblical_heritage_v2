// DS-1E regression tests: app updates keep current study data, and an
// older-app import can never replace it. Every check reopens the physical
// database file after closing the app's cached connection, so a live handle
// cannot hide a deleted or rebuilt database.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:studybible2/core/bootstrap/legacy_import_guard.dart';
import 'package:studybible2/core/bootstrap/library_root_service.dart';
import 'package:studybible2/core/bootstrap/local_settings_store.dart';
import 'package:studybible2/core/bootstrap/sandbox_bootstrap.dart';
import 'package:studybible2/core/bootstrap/startup_coordinator.dart';
import 'package:studybible2/core/database/elibrary_database.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/database/user_v2_schema.dart';

/// (table, marker column, marker value) for one CURRENT record of each kind
/// of study data the update path must preserve.
const _currentRecords = <(String, String, Object)>[
  ('notes', 'note_text', 'CURRENT note'),
  ('bookmarks', 'id', 'current-bookmark'),
  ('tag_groups', 'name', 'CURRENT group'),
  ('tag_items', 'id', 'current-tag-item'),
  ('hash_tags', 'tag', 'CURRENT hash'),
  ('highlights', 'verse_ref', 'CURRENT John 3:16'),
  ('memory_verses', 'group_name', 'CURRENT memory group'),
  ('library_items', 'title', 'CURRENT book'),
  ('elibrary_markups', 'selected_text_snapshot', 'CURRENT markup'),
  ('navigation_history', 'block_id', 4242),
  ('reading_history', 'id', 'current-reading-position'),
  ('app_settings', 'key', 'current_setting'),
  ('prefs', 'key', 'current_pref'),
];

const _legacyRecords = <(String, String, Object)>[
  ('hash_tags', 'tag', 'LEGACY hash'),
  ('highlights', 'verse_ref', 'LEGACY John 1:1'),
  ('memory_verses', 'verse_ref', 'LEGACY Psalm 1:1'),
  ('app_settings', 'key', 'legacy_setting'),
];

/// Inserts a row with [column] = [value], filling every other required
/// column with a placeholder so the test does not depend on schema details.
Future<void> _insertMarked(
  DatabaseExecutor db,
  String table,
  String column,
  Object value,
) async {
  final row = <String, Object?>{column: value};
  for (final info in await db.rawQuery('PRAGMA table_info($table)')) {
    final name = info['name'] as String;
    if (row.containsKey(name) || info['pk'] != 0) continue;
    if (info['notnull'] == 1 && info['dflt_value'] == null) {
      final type = (info['type'] as String? ?? '').toUpperCase();
      row[name] = type.contains('INT') ? 1 : '$table-$name-$value';
    }
  }
  if (table == 'memory_verses') row['verse_ref'] ??= 'CURRENT Psalm 23:1';
  await db.insert(table, row);
}

Future<void> _seed(Database db, List<(String, String, Object)> records) async {
  for (final (table, column, value) in records) {
    await _insertMarked(db, table, column, value);
  }
}

/// Opens the file read-only on its own connection and returns how many of
/// [records] are present.
Future<int> _presentOnDisk(
  String path,
  List<(String, String, Object)> records,
) async {
  final db = await openDatabase(path, readOnly: true, singleInstance: false);
  try {
    var present = 0;
    for (final (table, column, value) in records) {
      final rows = await db.query(table, where: '$column = ?', whereArgs: [value]);
      if (rows.isNotEmpty) present++;
    }
    return present;
  } finally {
    await db.close();
  }
}

Future<void> _installPathProviderMocks(Directory support, Directory docs) async {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getApplicationDocumentsDirectory'
            ? docs.path
            : support.path,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory supportDir;
  late Directory documentsDir;
  late Directory libraryRootDir;

  void installBuild(String build) => PackageInfo.setMockInitialValues(
    appName: 'StudyBible',
    packageName: 'test.studybible',
    version: '2.0.8',
    buildNumber: build,
    buildSignature: '',
  );

  setUp(() async {
    installBuild('158');
    supportDir = await Directory.systemTemp.createTemp('ds1e_support_');
    documentsDir = await Directory.systemTemp.createTemp('ds1e_documents_');
    libraryRootDir = await Directory.systemTemp.createTemp('ds1e_root_');
    LibraryRootService.instance.invalidateCachedSelection();
    await _installPathProviderMocks(supportDir, documentsDir);
    await LibraryRootService.instance.setLibraryRoot(path: libraryRootDir.path);
    await LocalSettingsStore.instance.ensureDeviceId();
  });

  tearDown(() async {
    await UserDatabase.instance.close();
    await ELibraryDatabase.instance.close();
    LibraryRootService.instance.invalidateCachedSelection();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    for (final dir in [supportDir, documentsDir, libraryRootDir]) {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });

  Future<String> rootDbPath() async => SandboxBootstrap.userDatabasePath();

  /// A real established install: first launch, then CURRENT study data.
  Future<void> establishCurrentData() async {
    await StartupCoordinator.instance.initialize();
    final db = await UserDatabase.instance.database;
    await _seed(db, _currentRecords);
    await UserDatabase.instance.close();
  }

  Future<String> createLegacyDatabase() async {
    final path = await SandboxBootstrap.legacyUserDatabasePath();
    await Directory(p.dirname(path)).create(recursive: true);
    final db = await openDatabase(path, singleInstance: false);
    await UserV2Schema.ensure(db, deviceId: 'legacy-device');
    await _seed(db, _legacyRecords);
    await db.close();
    return path;
  }

  Future<Database> createStandaloneDb(String path) async {
    await Directory(p.dirname(path)).create(recursive: true);
    final db = await openDatabase(path, singleInstance: false);
    await UserV2Schema.ensure(db, deviceId: 'test-device');
    return db;
  }

  Future<List<String>> upgradeBackupFolders() async {
    final root = Directory(
      await LibraryRootService.instance.backupRootPath(),
    );
    if (!await root.exists()) return const [];
    return [
      for (final entry in root.listSync())
        if (p.basename(entry.path).startsWith('pre_v2_upgrade_')) entry.path,
    ];
  }

  test('updates with older files present keep every current record', () async {
    await establishCurrentData();
    final legacyPath = await createLegacyDatabase();
    final legacyBytes = await File(legacyPath).readAsBytes();
    final journal = File(p.join(supportDir.path, 'Journal', 'journal.sqlite'));
    await journal.create(recursive: true);
    await journal.writeAsString('CURRENT journal bytes');
    final settings = await LocalSettingsStore.instance.load();
    settings['ds1e_marker'] = 'CURRENT';
    await LocalSettingsStore.instance.save(settings);
    final status =
        (await LocalSettingsStore.instance.loadMigrationState())['status'];

    for (final build in ['159', '160', '161']) {
      installBuild(build);
      await UserDatabase.instance.close();
      final startup = await StartupCoordinator.instance.initialize();
      expect(startup.isReady, isTrue, reason: 'build $build');
      expect(startup.requiresDecision, isFalse);
      await UserDatabase.instance.close();
      expect(
        await _presentOnDisk(await rootDbPath(), _currentRecords),
        _currentRecords.length,
      );
      expect(await _presentOnDisk(await rootDbPath(), _legacyRecords), 0);
    }
    expect(await File(legacyPath).readAsBytes(), legacyBytes);
    expect(await journal.readAsString(), 'CURRENT journal bytes');
    expect((await LocalSettingsStore.instance.load())['ds1e_marker'], 'CURRENT');
    expect(
      (await LocalSettingsStore.instance.loadMigrationState())['status'],
      status,
    );
  });

  test('a blocked import changes nothing when current data exists', () async {
    await establishCurrentData();
    final legacyPath = await createLegacyDatabase();
    await LocalSettingsStore.instance.saveMigrationState({
      'status': 'migration_failed',
    });
    expect((await StartupCoordinator.instance.initialize()).requiresDecision, isTrue);
    await UserDatabase.instance.close();

    final dbPath = await rootDbPath();
    final dbBytes = await File(dbPath).readAsBytes();
    final legacyBytes = await File(legacyPath).readAsBytes();
    final reviewed = (await LocalSettingsStore.instance.load())[
        'startup_reviewed_version'];

    final result = await StartupCoordinator.instance.backUpAndUpgrade();

    expect(result.importBlocked, isTrue);
    expect(result.requiresDecision, isTrue);
    expect(result.message, LegacyImportGuard.blockedMessage);
    expect(result.errorMessage, contains('already has current study data'));
    // Nothing opened or created a database, and keepCurrentData did not run.
    expect(UserDatabase.instance.hasOpenConnection, isFalse);
    expect(await File(dbPath).readAsBytes(), dbBytes);
    expect(await File('$dbPath-wal').exists(), isFalse);
    expect(
      await LocalSettingsStore.instance.loadMigrationState(),
      {'status': 'migration_failed'},
    );
    expect(
      (await LocalSettingsStore.instance.load())['startup_reviewed_version'],
      reviewed,
    );
    expect(await upgradeBackupFolders(), isEmpty);
    expect(await File(legacyPath).readAsBytes(), legacyBytes);
    expect(await _presentOnDisk(dbPath, _currentRecords), _currentRecords.length);
    expect(await _presentOnDisk(dbPath, _legacyRecords), 0);
  });

  test('blocked when only the Documents v2 copy holds current data', () async {
    await createLegacyDatabase();
    final mirrorPath = await SandboxBootstrap.legacyV2UserDatabasePath();
    final mirror = await createStandaloneDb(mirrorPath);
    await _seed(mirror, _currentRecords);
    await mirror.close();
    final mirrorBytes = await File(mirrorPath).readAsBytes();

    final result = await StartupCoordinator.instance.backUpAndUpgrade();

    expect(result.importBlocked, isTrue);
    expect(await File(await rootDbPath()).exists(), isFalse);
    expect(await File(mirrorPath).readAsBytes(), mirrorBytes);
    expect(await _presentOnDisk(mirrorPath, _currentRecords), _currentRecords.length);
  });

  test('blocked when the selected library folder is unavailable', () async {
    await createLegacyDatabase();
    await libraryRootDir.delete(recursive: true);
    LibraryRootService.instance.invalidateCachedSelection();

    final result = await StartupCoordinator.instance.backUpAndUpgrade();

    expect(result.importBlocked, isTrue);
    expect(result.errorMessage, contains('not available'));
    expect(await libraryRootDir.exists(), isFalse);
    expect(
      await File(await SandboxBootstrap.legacyV2UserDatabasePath()).exists(),
      isFalse,
    );
    expect(await upgradeBackupFolders(), isEmpty);
  });

  test('blocked when only a leftover WAL file exists', () async {
    await createLegacyDatabase();
    final dbPath = await rootDbPath();
    final wal = File('$dbPath-wal');
    await wal.create(recursive: true);

    final result = await StartupCoordinator.instance.backUpAndUpgrade();

    expect(result.importBlocked, isTrue);
    expect(await File(dbPath).exists(), isFalse);
    expect(await wal.exists(), isTrue);
  });

  test('first-time migration still imports when no current data exists', () async {
    final legacyPath = await createLegacyDatabase();
    final legacyBytes = await File(legacyPath).readAsBytes();

    final result = await StartupCoordinator.instance.backUpAndUpgrade();

    expect(result.importBlocked, isFalse);
    expect(result.phase, StartupPhase.migrationCompleted);
    await UserDatabase.instance.close();
    final db = await openDatabase(
      await rootDbPath(),
      readOnly: true,
      singleInstance: false,
    );
    expect(
      await db.query('highlights', where: 'verse_ref = ?', whereArgs: ['LEGACY John 1:1']),
      hasLength(1),
    );
    expect((await db.rawQuery('SELECT COUNT(*) AS n FROM tag_items')).single['n'], 1);
    await db.close();
    final folders = await upgradeBackupFolders();
    expect(folders, hasLength(1));
    final copies = Directory(folders.single)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => listEquals(f.readAsBytesSync(), legacyBytes));
    expect(copies, isNotEmpty);
    expect(await File(legacyPath).readAsBytes(), legacyBytes);
  });

  test('an open requested during the import waits until it finishes', () async {
    await createLegacyDatabase();

    final importing = StartupCoordinator.instance.backUpAndUpgrade();
    // Requested while the import holds exclusive access.
    final competing = UserDatabase.instance.database.then((db) async {
      final imported = await db.query(
        'highlights',
        where: 'verse_ref = ?',
        whereArgs: ['LEGACY John 1:1'],
      );
      final status =
          (await LocalSettingsStore.instance.loadMigrationState())['status'];
      return (imported.length, status);
    });

    final result = await importing;
    final (importedRows, statusSeenByCompetitor) = await competing;
    expect(result.phase, StartupPhase.migrationCompleted);
    expect(importedRows, 1);
    expect(statusSeenByCompetitor, 'migration_completed');
  });

  test('an open already in progress makes the import refuse', () async {
    final legacyPath = await createLegacyDatabase();
    final legacyBytes = await File(legacyPath).readAsBytes();

    // Another part of the app starts opening (and so creating) user.db first.
    final opening = UserDatabase.instance.database;
    final result = await StartupCoordinator.instance.backUpAndUpgrade();
    final db = await opening;
    await _insertMarked(db, 'notes', 'note_text', 'CURRENT note');

    expect(result.importBlocked, isTrue);
    expect(await upgradeBackupFolders(), isEmpty);
    expect(
      (await LocalSettingsStore.instance.loadMigrationState())['status'],
      isNot('migration_completed'),
    );
    await UserDatabase.instance.close();
    final dbPath = await rootDbPath();
    expect(await _presentOnDisk(dbPath, _currentRecords.take(1).toList()), 1);
    expect(await _presentOnDisk(dbPath, _legacyRecords), 0);
    expect(await File(legacyPath).readAsBytes(), legacyBytes);
  });

  test('the import point refuses instead of deleting current data', () async {
    final db = await createStandaloneDb(await rootDbPath());
    await _seed(db, _currentRecords);
    await db.close();

    await expectLater(
      LegacyImportGuard.ensureNoCurrentDatabase(),
      throwsA(isA<StateError>()),
    );
    expect(
      await _presentOnDisk(await rootDbPath(), _currentRecords),
      _currentRecords.length,
    );
  });
}
