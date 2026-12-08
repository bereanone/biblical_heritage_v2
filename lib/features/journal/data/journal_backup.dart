import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/bootstrap/sandbox_bootstrap.dart';
import 'journal_repository.dart';

class JournalBackup {
  static const archiveEntry = 'journal.sqlite';

  static Future<bool> snapshot(
    File target, {
    JournalRepository? repository,
  }) async {
    final path = await (repository ?? JournalRepository.instance)
        .resolvedDatabasePath();
    if (!await File(path).exists()) return false;

    SandboxBootstrap.ensureSqfliteInitializedOnce();
    final db = await openDatabase(target.path, singleInstance: false);
    try {
      // Copy through SQLite in one transaction so the snapshot includes
      // changes still in the source WAL. ATTACH also works on Android's
      // SQLite releases that predate VACUUM INTO.
      await db.execute('ATTACH DATABASE ? AS source_journal', [path]);
      await db.transaction((txn) async {
        final version = await _validateSchema(txn, 'source_journal');
        final schema = await txn.rawQuery('''
          SELECT type, name, sql FROM source_journal.sqlite_master
          WHERE type IN ('table', 'index') AND sql IS NOT NULL
            AND name NOT GLOB 'sqlite_*'
          ORDER BY type DESC
        ''');
        for (final entry in schema) {
          await txn.execute(entry['sql'] as String);
          if (entry['type'] == 'table') {
            final name = _identifier(entry['name'] as String);
            await txn.execute(
              'INSERT INTO main.$name SELECT * FROM source_journal.$name',
            );
          }
        }
        if (version >= 5) {
          await txn.execute('DELETE FROM main.sqlite_sequence');
          await txn.execute('''
            INSERT INTO main.sqlite_sequence SELECT * FROM source_journal.sqlite_sequence
          ''');
        }
        await txn.execute('PRAGMA main.user_version = $version');
      });
      await db.execute('DETACH DATABASE source_journal');
      await _prepare(db);
    } finally {
      await db.close();
    }
    return true;
  }

  static Future<void> prepareRestore(File staged) async {
    SandboxBootstrap.ensureSqfliteInitializedOnce();
    final db = await openDatabase(staged.path, singleInstance: false);
    try {
      await _prepare(db);
      // A standalone archive may have been created using WAL mode. Move any
      // staged writes into the database before the file replaces the target.
      final journalMode = await db.rawQuery('PRAGMA journal_mode = DELETE');
      if (journalMode.single.values.single != 'delete') {
        throw StateError('The Journal backup could not be made standalone.');
      }
    } finally {
      await db.close();
    }
  }

  static Future<void> _prepare(Database db) async {
    final version = await _validateSchema(db, 'main');
    final integrity = await db.rawQuery('PRAGMA integrity_check');
    final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');
    if (integrity.length != 1 ||
        integrity.single.values.single != 'ok' ||
        foreignKeys.isNotEmpty) {
      throw const FormatException('The Journal backup database is damaged.');
    }
    if (version >= 5) await _removeDeviceGrants(db);
  }

  static Future<int> _validateSchema(DatabaseExecutor db, String schema) async {
    final versions = await db.rawQuery('PRAGMA $schema.user_version');
    final version = versions.single.values.single as int;
    if (version < 1 || version > JournalRepository.schemaVersion) {
      throw FormatException('Unsupported Journal database version $version.');
    }
    final tables = <String, List<String>>{
      'documents': [
        'id',
        'title',
        'html',
        'revision',
        'updated',
        'position',
        if (version >= 2) 'folder_id',
        if (version >= 4) 'trashed_at',
        if (version >= 5) 'word_original',
        if (version >= 6) 'saved_file_snapshot',
      ],
      if (version >= 8)
        'image_library': [
          'id',
          'title',
          'caption',
          'scripture',
          'tags',
          'bytes',
          'thumbnail',
        ],
      'contexts': ['document_id', 'context_key', 'label', 'uri'],
      'layout': ['key', 'value'],
      if (version >= 2) ...{
        'folders': ['id', 'name', 'parent_id'],
        'lesson_readings': ['date', 'title', 'content'],
      },
      if (version >= 3)
        'lesson_annotations': [
          'document_id',
          'lesson_date',
          'block',
          'kind',
          'anchor',
          'text',
        ],
      if (version >= 5)
        'recovery': [
          'id',
          'document_id',
          'title',
          'html',
          'saved',
          'reason',
          'document_snapshot',
        ],
    };
    final definitions = await db.rawQuery(
      "SELECT name FROM $schema.sqlite_master WHERE type = 'table'",
    );
    final tableNames = definitions.map((entry) => entry['name']).toSet();
    for (final entry in tables.entries) {
      final columns = await db.rawQuery(
        'PRAGMA $schema.table_info(${_identifier(entry.key)})',
      );
      if (!tableNames.contains(entry.key) ||
          !columns
              .map((column) => column['name'])
              .toSet()
              .containsAll(entry.value)) {
        throw FormatException(
          'The Journal database is missing ${entry.key} data.',
        );
      }
    }
    return version;
  }

  static Future<void> _removeDeviceGrants(Database db) async {
    await db.rawQuery('PRAGMA secure_delete = ON');
    final updated = await db.transaction((txn) async {
      final references = await txn.query(
        'documents',
        columns: ['id', 'word_original'],
        where: 'word_original IS NOT NULL',
      );
      var changed = false;
      for (final row in references) {
        final original = row['word_original'];
        final receipt = _reconnectReceipt(original);
        if (receipt == original) continue;
        await txn.update(
          'documents',
          {'word_original': receipt},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        changed = true;
      }
      return changed;
    });
    // Clean up any unused pages from old archives as well as current rows.
    if (updated) await db.execute('VACUUM');
  }

  static String? _reconnectReceipt(Object? original) {
    if (original is! String) return null;
    try {
      final reference = jsonDecode(original);
      if (reference case {
        'name': final String name,
        'fingerprint': final String fingerprint,
      } when name.isNotEmpty && fingerprint.isNotEmpty) {
        return jsonEncode({
          'name': name,
          'fingerprint': fingerprint,
          'needsSelection': true,
        });
      }
    } on FormatException {
      // Older opaque references cannot be used to reconnect a saved file.
    }
    return null;
  }

  static String _identifier(String name) => '"${name.replaceAll('"', '""')}"';
}
