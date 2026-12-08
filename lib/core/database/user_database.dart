import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../bootstrap/sandbox_bootstrap.dart';
import '../bootstrap/local_settings_store.dart';
import '../bootstrap/library_root_service.dart';
import 'user_v2_schema.dart';

const bool kLogKnownSqfliteFalsePositives = false;

class UserDatabase {
  UserDatabase._();

  static final UserDatabase instance = UserDatabase._();

  static const _exclusiveZoneKey = #userDatabaseExclusiveOwner;

  Database? _database;
  Future<Database>? _opening;
  Future<void>? _restoreFinished;
  Object? _exclusiveOwner;

  /// True while a connection is open or being opened in this process.
  bool get hasOpenConnection => _database != null || _opening != null;

  bool get _ownsExclusiveAccess =>
      _exclusiveOwner != null &&
      identical(Zone.current[_exclusiveZoneKey], _exclusiveOwner);

  Future<Database> get database async {
    while (_restoreFinished != null && !_ownsExclusiveAccess) {
      await _restoreFinished;
    }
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

  Future<void> withClosedDatabaseForRestore(
    Future<void> Function() restore,
  ) async {
    if (_restoreFinished != null) {
      throw StateError('A user-data restore is already in progress.');
    }
    final completion = Completer<void>();
    _restoreFinished = completion.future;
    try {
      try {
        await _opening;
      } catch (_) {
        // A valid backup can replace a database that failed to open.
      }
      await close();
      await restore();
    } finally {
      _restoreFinished = null;
      completion.complete();
    }
  }

  /// Runs [body] while every other caller of [database] in this process
  /// waits, so nothing can create or open user.db between a safety check
  /// and the work that depends on it. An open already in flight finishes
  /// first. Only code inside [body] may open the database meanwhile.
  Future<T> withExclusiveAccess<T>(Future<T> Function() body) async {
    while (_restoreFinished != null) {
      await _restoreFinished;
    }
    final completion = Completer<void>();
    final owner = Object();
    _restoreFinished = completion.future;
    _exclusiveOwner = owner;
    try {
      try {
        await _opening;
      } catch (_) {
        // A failed open leaves nothing open; the body checks the files.
      }
      return await runZoned(body, zoneValues: {_exclusiveZoneKey: owner});
    } finally {
      _exclusiveOwner = null;
      _restoreFinished = null;
      completion.complete();
    }
  }

  Future<Database> _openDatabase() async {
    final dbPath = await _ensureWritableUserDb();
    final deviceId = await LocalSettingsStore.instance.ensureDeviceId();
    final db = await openDatabase(
      dbPath,
      version: 1,
      onConfigure: (database) async {
        await _executePragmaNonFatal(
          database,
          label: 'user.db',
          actionLabel: 'enabling WAL',
          sql: 'PRAGMA journal_mode=WAL',
          returnsRows: true,
        );
        await _executePragmaNonFatal(
          database,
          label: 'user.db',
          actionLabel: 'setting busy_timeout',
          sql: 'PRAGMA busy_timeout = 5000',
          returnsRows: true,
        );
      },
      onCreate: (database, version) async {
        await UserV2Schema.ensure(database, deviceId: deviceId);
      },
      onOpen: (database) async {
        await UserV2Schema.ensure(database, deviceId: deviceId);
      },
    );
    return db;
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
      debugPrint('UserDatabase[$label]: $actionLabel succeeded.');
    } on DatabaseException catch (error) {
      if (_isKnownWalFalsePositive(error)) {
        if (kLogKnownSqfliteFalsePositives) {
          debugPrint(
            'UserDatabase[$label]: ignoring known sqflite false-positive while '
            '$actionLabel: '
            '$error',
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

  Future<String> _ensureWritableUserDb() async {
    final writablePath = await SandboxBootstrap.userDatabasePath();
    final writableFile = File(writablePath);
    if (!writableFile.existsSync()) {
      writableFile.parent.createSync(recursive: true);
      final selection = await LibraryRootService.instance.loadSelection();
      final legacyPath = await SandboxBootstrap.legacyV2UserDatabasePath();
      final legacyFile = File(legacyPath);
      if (selection.path != null &&
          selection.exists &&
          writablePath != legacyPath &&
          await legacyFile.exists() &&
          legacyFile.lengthSync() > 0) {
        await LibraryRootService.instance.ensureStructure(selection.path);
        await legacyFile.copy(writablePath);
      } else {
        writableFile.createSync(recursive: true);
      }
    }
    return writablePath;
  }
}
