import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/app_info/app_version_info.dart';
import '../../../core/bootstrap/library_root_native.dart';
import '../../../core/bootstrap/library_root_service.dart';
import '../../../core/bootstrap/local_settings_store.dart';
import '../../../core/bootstrap/sandbox_bootstrap.dart';
import '../../../core/database/user_database.dart';
import '../../journal/data/journal_backup.dart';
import '../../journal/data/journal_repository.dart';

String _formatBytes(int value) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = value.toDouble();
  var unitIndex = 0;
  while (size >= 1024 && unitIndex < units.length - 1) {
    size /= 1024;
    unitIndex += 1;
  }
  return '${size.toStringAsFixed(size < 10 && unitIndex > 0 ? 1 : 0)} ${units[unitIndex]}';
}

Object? _manifestValue(Map<String, Object?> manifest, List<String> keys) {
  for (final key in keys) {
    if (manifest.containsKey(key)) {
      return manifest[key];
    }
  }
  return null;
}

String? _manifestString(Map<String, Object?> manifest, List<String> keys) {
  final value = _manifestValue(manifest, keys);
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _manifestInt(Map<String, Object?> manifest, List<String> keys) {
  final value = _manifestValue(manifest, keys);
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _manifestDateTime(Map<String, Object?> manifest, List<String> keys) {
  final text = _manifestString(manifest, keys);
  if (text == null) return null;
  return DateTime.tryParse(text);
}

List<String> _manifestStringList(
  Map<String, Object?> manifest,
  List<String> keys,
) {
  final value = _manifestValue(manifest, keys);
  if (value is List) {
    return value.map((item) => item.toString()).toList();
  }
  return const <String>[];
}

class StudyBibleBackupResult {
  const StudyBibleBackupResult({
    required this.backupPath,
    required this.archiveName,
    required this.manifestEntryPath,
    required this.includedFiles,
    required this.excludedFiles,
    required this.tableCounts,
    required this.databaseCopyMethod,
    required this.databaseVersion,
    required this.warnings,
    required this.rootPath,
    required this.rootSource,
    required this.rootStatus,
  });

  final String backupPath;
  final String archiveName;
  final String manifestEntryPath;
  final List<String> includedFiles;
  final List<String> excludedFiles;
  final Map<String, int> tableCounts;
  final String databaseCopyMethod;
  final int databaseVersion;
  final List<String> warnings;
  final String? rootPath;
  final String rootSource;
  final String rootStatus;
}

class StudyBibleBackupInspectionResult {
  const StudyBibleBackupInspectionResult({
    required this.archivePath,
    required this.archiveName,
    required this.backupFormatVersion,
    required this.appName,
    required this.appVersion,
    required this.createdAtUtc,
    required this.createdAtLocal,
    required this.schemaOrAppDataVersion,
    required this.rootPath,
    required this.rootSource,
    required this.rootStatus,
    required this.includedFiles,
    required this.includedDataTypes,
    required this.optionalFiles,
    required this.totalFileCount,
    required this.totalSizeBytes,
    required this.requiredFileChecks,
    required this.optionalMediaPresent,
    required this.warnings,
    required this.errors,
    required this.manifest,
  });

  final String archivePath;
  final String archiveName;
  final int? backupFormatVersion;
  final String? appName;
  final String? appVersion;
  final DateTime? createdAtUtc;
  final DateTime? createdAtLocal;
  final int? schemaOrAppDataVersion;
  final String? rootPath;
  final String? rootSource;
  final String? rootStatus;
  final List<String> includedFiles;
  final List<String> includedDataTypes;
  final List<String> optionalFiles;
  final int totalFileCount;
  final int totalSizeBytes;
  final Map<String, bool> requiredFileChecks;
  final bool optionalMediaPresent;
  final List<String> warnings;
  final List<String> errors;
  final Map<String, Object?> manifest;

  bool get includesJournal =>
      includedFiles.contains(JournalBackup.archiveEntry);

  bool get isPass =>
      errors.isEmpty && requiredFileChecks.values.every((value) => value);

  String? userFacingFailureMessage() {
    final manifestProblem =
        !includedFiles.contains('backup_manifest.json') ||
        errors.any(
          (error) =>
              error.contains('backup_manifest.json was not found.') ||
              error.contains('Could not read backup archive:') ||
              error.contains('backup_format_version is missing or invalid.'),
        ) ||
        (backupFormatVersion == null);
    if (manifestProblem) {
      return 'This does not appear to be a StudyBible2 backup file.';
    }

    final missingRequiredFiles =
        requiredFileChecks.values.any((value) => !value) ||
        errors.any(
          (error) => error.contains(
            'One or more required StudyBible2 backup files are missing.',
          ),
        );
    if (missingRequiredFiles) {
      return 'This backup cannot be restored because required user-data files are missing.';
    }

    return null;
  }

  String toDiagnosticText() {
    final buffer = StringBuffer();
    void line(String label, Object? value) {
      buffer.writeln('$label: ${value ?? '(not set)'}');
    }

    line('Result', isPass ? 'PASS' : 'FAIL');
    final failureMessage = userFacingFailureMessage();
    if (failureMessage != null) {
      line('Reason', failureMessage);
    }
    line('Archive', archiveName);
    line('Archive path', archivePath);
    line('Backup format version', backupFormatVersion);
    line('App name', appName);
    line('App version', appVersion);
    line('Backup created at UTC', createdAtUtc?.toIso8601String());
    line('Backup created at local', createdAtLocal?.toIso8601String());
    line('Source schema/app data version', schemaOrAppDataVersion);
    line('Source root path', rootPath);
    line('Source root source', rootSource);
    line('Source root status', rootStatus);
    line(
      'Included data types',
      includedDataTypes.isEmpty ? null : includedDataTypes.join(', '),
    );
    line(
      'Included files',
      includedFiles.isEmpty ? null : includedFiles.join('\n  '),
    );
    line(
      'Optional files',
      optionalFiles.isEmpty ? null : optionalFiles.join('\n  '),
    );
    line('File count', totalFileCount);
    line('Total size', _formatBytes(totalSizeBytes));
    requiredFileChecks.forEach((name, passed) {
      line('Required $name', passed ? 'present' : 'missing');
    });
    line('Optional library/media present', optionalMediaPresent ? 'yes' : 'no');
    if (warnings.isNotEmpty) {
      line('Warnings', warnings.join('\n  '));
    }
    if (errors.isNotEmpty) {
      line('Errors', errors.join('\n  '));
    }
    return buffer.toString().trimRight();
  }
}

class StudyBibleBackupRestoreResult {
  const StudyBibleBackupRestoreResult({
    required this.archivePath,
    required this.inspection,
    required this.targetRootPath,
    required this.userDatabasePath,
    required this.localSettingsPath,
    required this.restoredFiles,
    required this.safetyBackupPath,
    required this.success,
    required this.warnings,
    required this.errors,
  });

  final String archivePath;
  final StudyBibleBackupInspectionResult inspection;
  final String? targetRootPath;
  final String? userDatabasePath;
  final String? localSettingsPath;
  final List<String> restoredFiles;
  final String? safetyBackupPath;
  final bool success;
  final List<String> warnings;
  final List<String> errors;

  String toDiagnosticText() {
    final buffer = StringBuffer();
    void line(String label, Object? value) {
      buffer.writeln('$label: ${value ?? '(not set)'}');
    }

    line('Result', success ? 'PASS' : 'FAIL');
    line('Archive', archivePath);
    line('Target root path', targetRootPath);
    line('User database path', userDatabasePath);
    line('Local settings path', localSettingsPath);
    line('Safety backup', safetyBackupPath ?? 'not created');
    line(
      'Restored files',
      restoredFiles.isEmpty ? null : restoredFiles.join('\n  '),
    );
    if (warnings.isNotEmpty) {
      line('Warnings', warnings.join('\n  '));
    }
    if (errors.isNotEmpty) {
      line('Errors', errors.join('\n  '));
    }
    buffer.writeln();
    buffer.writeln('Validation report');
    buffer.writeln(inspection.toDiagnosticText());
    return buffer.toString().trimRight();
  }
}

class StudyBibleBackupService {
  StudyBibleBackupService._();

  static final StudyBibleBackupService instance = StudyBibleBackupService._();

  static const _iosFiles = MethodChannel('studybible/journal_files');
  static const _appName = 'Biblical Heritage';
  static const _backupFormatVersion = 2;
  static const _backupManifestPath = 'backup_manifest.json';
  static const _userDatabaseFileName = 'user.db';
  static const _localSettingsFileName = 'local_settings.json';
  static const _journalDataType = 'journal_database';
  static const _sqliteSidecars = ['-wal', '-shm', '-journal'];
  static const _libraryRootSettingKeys = [
    'library_root_path',
    'library_root_bookmark',
    'library_root_source',
  ];
  static const _tableCountsFileName = 'table_counts.json';
  static const _optionalMediaPrefixes = <String>[
    'Media/',
    'Graphics/',
    'Images/',
    'ePubs/',
    'PDFs/',
  ];

  Future<void> _previousOperation = Future.value();

  Future<T> _runOperation<T>(Future<T> Function() operation) async {
    final previous = _previousOperation;
    final completion = Completer<void>();
    _previousOperation = completion.future;
    try {
      await previous;
      return await operation();
    } finally {
      completion.complete();
    }
  }

  bool get supportsFolderChooser => !Platform.isIOS;

  Future<String> defaultBackupParentFolder() async {
    final backupRoot = await LibraryRootService.instance.backupRootPath();
    await Directory(backupRoot).create(recursive: true);
    return backupRoot;
  }

  Future<String?> chooseBackupParentFolder() async {
    if (!supportsFolderChooser) {
      return null;
    }
    final picked = await LibraryRootNative.pickFolder();
    final path = picked?.path.trim() ?? '';
    if (path.isEmpty) return null;
    return path;
  }

  Future<String?> chooseBackupArchivePath() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose a StudyBible2 backup',
      allowMultiple: false,
      type: FileType.custom,
      allowedExtensions: const <String>['zip'],
    );
    final path = result?.files.single.path?.trim() ?? '';
    if (path.isEmpty) return null;
    return path;
  }

  Future<StudyBibleBackupResult?> createBackup() =>
      _runOperation(_createBackup);

  Future<StudyBibleBackupResult?> _createBackup() async {
    final selection = await LibraryRootService.instance.loadSelection();
    final rootPath = selection.path?.trim();
    final rootSource = selection.sourceLabel;
    final rootStatus = selection.statusLabel;
    final createdAtUtc = DateTime.now().toUtc();
    final createdAtLocal = createdAtUtc.toLocal();
    final archiveName = _archiveName(createdAtLocal);

    final tempParent = await getTemporaryDirectory();
    final stagingDir = Directory(
      p.join(
        tempParent.path,
        'studybible_backup_${createdAtUtc.microsecondsSinceEpoch}',
      ),
    );
    var archiveFile = File(
      p.join(
        tempParent.path,
        'tmp_${createdAtUtc.microsecondsSinceEpoch}_$archiveName',
      ),
    );
    Directory? iosExportDirectory;

    try {
      await stagingDir.create(recursive: true);
      if (Platform.isIOS) {
        final directory = await tempParent.createTemp(
          'studybible_backup_export_',
        );
        iosExportDirectory = directory;
        archiveFile = File(p.join(directory.path, archiveName));
      }
      final sourceDbPath = await SandboxBootstrap.userDatabasePath();
      final sourceDbFile = File(sourceDbPath);
      if (!await sourceDbFile.exists() || await sourceDbFile.length() <= 0) {
        throw StateError('user.db was not found or is empty.');
      }

      final db = await UserDatabase.instance.database;
      await _checkpointWalBestEffort(db);
      final tableCounts = await _loadTableCounts(db);
      final databaseVersion = await db.getVersion();
      final localSettings = await LocalSettingsStore.instance.load();
      final warnings = <String>[
        'Downloaded EGW EPUB/PDF files are excluded by default.',
        'Caches and derived indexes are not exported separately.',
      ];
      final excludedFiles = <String>[
        'Downloaded EGW EPUB/PDF library files',
        'Caches and derived indexes',
        'Temporary folders',
      ];

      final userDbTarget = File(p.join(stagingDir.path, 'user.db'));
      var databaseCopyMethod = 'vacuum_into';
      try {
        await db.execute('VACUUM INTO ${_sqlQuote(userDbTarget.path)}');
      } catch (_) {
        databaseCopyMethod = 'file_copy_with_wal';
        await sourceDbFile.copy(userDbTarget.path);
        await _copySidecarIfPresent(
          sourceDbPath: sourceDbPath,
          targetDbPath: userDbTarget.path,
          sidecarSuffix: '-wal',
        );
        await _copySidecarIfPresent(
          sourceDbPath: sourceDbPath,
          targetDbPath: userDbTarget.path,
          sidecarSuffix: '-shm',
        );
        await _copySidecarIfPresent(
          sourceDbPath: sourceDbPath,
          targetDbPath: userDbTarget.path,
          sidecarSuffix: '-journal',
        );
      }

      final localSettingsFile = File(
        p.join(stagingDir.path, _localSettingsFileName),
      );
      await localSettingsFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(localSettings),
        flush: true,
      );

      final tableCountsFile = File(
        p.join(stagingDir.path, _tableCountsFileName),
      );
      await tableCountsFile.writeAsString(
        const JsonEncoder.withIndent(
          '  ',
        ).convert(<String, Object?>{'table_counts': tableCounts}),
        flush: true,
      );

      final journalTarget = File(
        p.join(stagingDir.path, JournalBackup.archiveEntry),
      );
      final includesJournal = await JournalBackup.snapshot(journalTarget);
      final includedFiles = [
        _backupManifestPath,
        _userDatabaseFileName,
        _localSettingsFileName,
        _tableCountsFileName,
        if (includesJournal) JournalBackup.archiveEntry,
      ];
      if (includesJournal) {
        await _verifyBackupFile(journalTarget);
        excludedFiles.add('External Journal files and device access grants');
        warnings.add(
          'Reconnect saved Journal Word or PDF files after restoring.',
        );
      }

      final manifest = <String, Object?>{
        'backup_format_version': _backupFormatVersion,
        'app_name': _appName,
        'app_version': await AppVersionInfo.versionWithBuild(),
        'backup_created_at_utc': createdAtUtc.toIso8601String(),
        'backup_created_at_local': createdAtLocal.toIso8601String(),
        'platform': Platform.operatingSystem,
        'database_file_names': <String>[
          _userDatabaseFileName,
          if (includesJournal) JournalBackup.archiveEntry,
        ],
        'included_data_types': <String>[
          'user_database',
          'local_settings',
          'table_counts',
          if (includesJournal) _journalDataType,
        ],
        'included_files': includedFiles,
        'excluded_files': excludedFiles,
        'schema_or_app_data_version': databaseVersion,
        'required_user_database_files': <String>[
          _userDatabaseFileName,
          if (includesJournal) JournalBackup.archiveEntry,
        ],
        'optional_library_media_included': false,
        'optional_library_media_files': <String>[],
        'table_counts': tableCounts,
        'database_copy_method': databaseCopyMethod,
        'root_path': rootPath,
        'root_source': rootSource,
        'root_status': rootStatus,
        'warnings': warnings,
      };
      final manifestFile = File(p.join(stagingDir.path, _backupManifestPath));
      await manifestFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifest),
        flush: true,
      );

      await _verifyBackupFile(userDbTarget);
      await _verifyBackupFile(localSettingsFile);
      await _verifyBackupFile(tableCountsFile);
      await _verifyBackupFile(manifestFile);

      final encoder = ZipFileEncoder();
      await encoder.zipDirectory(
        stagingDir,
        filename: archiveFile.path,
        modified: createdAtUtc,
      );

      if (!await archiveFile.exists() || await archiveFile.length() <= 0) {
        throw StateError('Backup archive was not created.');
      }

      final savedPath = Platform.isIOS
          ? await _iosFiles.invokeMethod<String>(
              'saveBackupArchive',
              archiveFile.path,
            )
          : await FilePicker.platform.saveFile(
              dialogTitle: 'Save $archiveName',
              fileName: archiveName,
              initialDirectory: tempParent.path,
              type: FileType.custom,
              allowedExtensions: const <String>['zip'],
              bytes: Platform.isAndroid
                  ? await archiveFile.readAsBytes()
                  : null,
            );

      if (savedPath == null || savedPath.trim().isEmpty) {
        return null;
      }

      if (!Platform.isIOS && !Platform.isAndroid) {
        await File(
          savedPath,
        ).writeAsBytes(await archiveFile.readAsBytes(), flush: true);
      }

      return StudyBibleBackupResult(
        backupPath: savedPath,
        archiveName: archiveName,
        manifestEntryPath: _backupManifestPath,
        includedFiles: includedFiles,
        excludedFiles: excludedFiles,
        tableCounts: tableCounts,
        databaseCopyMethod: databaseCopyMethod,
        databaseVersion: databaseVersion,
        warnings: warnings,
        rootPath: rootPath,
        rootSource: rootSource,
        rootStatus: rootStatus,
      );
    } finally {
      if (await stagingDir.exists()) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup only.
        }
      }
      try {
        if (iosExportDirectory != null) {
          await iosExportDirectory.delete(recursive: true);
        } else if (await archiveFile.exists()) {
          await archiveFile.delete();
        }
      } catch (_) {
        // Best-effort cleanup only.
      }
    }
  }

  Future<Map<String, int>> _loadTableCounts(Database db) async {
    final rows = await db.rawQuery('''
      SELECT name
      FROM sqlite_master
      WHERE type = 'table'
        AND name NOT LIKE 'sqlite_%'
      ORDER BY name COLLATE NOCASE ASC
    ''');
    final counts = <String, int>{};
    for (final row in rows) {
      final table = row['name']?.toString().trim() ?? '';
      if (table.isEmpty) continue;
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS cnt FROM ${_quoteIdentifier(table)}',
      );
      final count = countRows.isNotEmpty
          ? (countRows.first['cnt'] as num?)?.toInt() ?? 0
          : 0;
      counts[table] = count;
    }
    return counts;
  }

  Future<void> _copySidecarIfPresent({
    required String sourceDbPath,
    required String targetDbPath,
    required String sidecarSuffix,
  }) async {
    final source = File('$sourceDbPath$sidecarSuffix');
    if (!await source.exists()) return;
    final target = File('$targetDbPath$sidecarSuffix');
    await source.copy(target.path);
  }

  Future<void> _checkpointWalBestEffort(Database db) async {
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(PASSIVE)');
    } catch (_) {
      // If the checkpoint cannot run, the backup can still fall back to a
      // sidecar-aware file copy.
    }
  }

  Future<void> _verifyBackupFile(File file) async {
    if (!await file.exists()) {
      throw StateError('Backup file missing: ${file.path}');
    }
    if (await file.length() <= 0) {
      throw StateError('Backup file is empty: ${file.path}');
    }
  }

  String _archiveName(DateTime localTime) {
    final year = localTime.year.toString().padLeft(4, '0');
    final month = localTime.month.toString().padLeft(2, '0');
    final day = localTime.day.toString().padLeft(2, '0');
    final hour = localTime.hour.toString().padLeft(2, '0');
    final minute = localTime.minute.toString().padLeft(2, '0');
    final timestamp = '$year$month${day}_$hour$minute';
    return 'BiblicalHeritage_Backup_$timestamp.zip';
  }

  String _sqlQuote(String input) {
    return "'${input.replaceAll("'", "''")}'";
  }

  String _quoteIdentifier(String input) {
    return '"${input.replaceAll('"', '""')}"';
  }

  Future<StudyBibleBackupInspectionResult> inspectBackupArchive(
    String archivePath,
  ) async {
    final archiveFile = File(archivePath);
    final archiveName = p.basename(archivePath);
    final errors = <String>[];
    final warnings = <String>[];
    final requiredFileChecks = <String, bool>{
      _userDatabaseFileName: false,
      _localSettingsFileName: false,
      _tableCountsFileName: false,
    };
    final includedFiles = <String>[];
    final includedDataTypes = <String>[];
    final optionalFiles = <String>[];
    Map<String, Object?> manifest = <String, Object?>{};
    int? backupFormatVersion;
    String? appName;
    String? appVersion;
    DateTime? createdAtUtc;
    DateTime? createdAtLocal;
    int? schemaOrAppDataVersion;
    String? rootPath;
    String? rootSource;
    String? rootStatus;
    var totalFileCount = 0;
    var totalSizeBytes = 0;
    var optionalMediaPresent = false;
    var journalHasData = false;

    if (!await archiveFile.exists()) {
      errors.add('Backup file not found.');
      return StudyBibleBackupInspectionResult(
        archivePath: archivePath,
        archiveName: archiveName,
        backupFormatVersion: backupFormatVersion,
        appName: appName,
        appVersion: appVersion,
        createdAtUtc: createdAtUtc,
        createdAtLocal: createdAtLocal,
        schemaOrAppDataVersion: schemaOrAppDataVersion,
        rootPath: rootPath,
        rootSource: rootSource,
        rootStatus: rootStatus,
        includedFiles: includedFiles,
        includedDataTypes: includedDataTypes,
        optionalFiles: optionalFiles,
        totalFileCount: totalFileCount,
        totalSizeBytes: totalSizeBytes,
        requiredFileChecks: requiredFileChecks,
        optionalMediaPresent: optionalMediaPresent,
        warnings: warnings,
        errors: errors,
        manifest: manifest,
      );
    }

    try {
      final bytes = await archiveFile.readAsBytes();
      if (bytes.isEmpty) {
        errors.add('Backup file is empty.');
      } else {
        final archive = ZipDecoder().decodeBytes(bytes, verify: true);
        for (final entry in archive.files) {
          final normalizedPath = _normalizeArchivePath(entry.name);
          if (normalizedPath == null) {
            errors.add('Archive contains an unsafe path: ${entry.name}');
            continue;
          }
          if (entry.isSymbolicLink) {
            errors.add('Archive contains a symbolic link: ${entry.name}');
            continue;
          }
          if (!entry.isFile) {
            continue;
          }

          totalFileCount += 1;
          totalSizeBytes += entry.size;
          if (includedFiles.contains(normalizedPath)) {
            errors.add('Archive contains a duplicate file: $normalizedPath');
            continue;
          }
          includedFiles.add(normalizedPath);
          if (_isOptionalMediaPath(normalizedPath)) {
            optionalFiles.add(normalizedPath);
            optionalMediaPresent = true;
          }

          if (normalizedPath == _backupManifestPath) {
            final rawManifest = utf8.decode(entry.content as List<int>);
            final decoded = jsonDecode(rawManifest);
            if (decoded is Map) {
              manifest = decoded.map(
                (key, value) => MapEntry(key.toString(), value),
              );
            } else {
              errors.add(
                'backup_manifest.json does not contain a JSON object.',
              );
            }
          } else if (normalizedPath == JournalBackup.archiveEntry) {
            journalHasData = entry.size > 0;
          } else if (normalizedPath == _userDatabaseFileName) {
            requiredFileChecks[_userDatabaseFileName] = entry.size > 0;
          } else if (normalizedPath == _localSettingsFileName) {
            requiredFileChecks[_localSettingsFileName] = entry.size > 0;
          } else if (normalizedPath == _tableCountsFileName) {
            requiredFileChecks[_tableCountsFileName] = entry.size > 0;
          }
        }
      }
    } catch (error) {
      errors.add('Could not read backup archive: $error');
    }

    backupFormatVersion = _manifestInt(manifest, <String>[
      'backup_format_version',
      'backupFormatVersion',
    ]);
    appName = _manifestString(manifest, <String>['app_name', 'appName']);
    appVersion = _manifestString(manifest, <String>[
      'app_version',
      'appVersion',
    ]);
    createdAtUtc = _manifestDateTime(manifest, <String>[
      'backup_created_at_utc',
      'backupCreatedAtUtc',
    ]);
    createdAtLocal = _manifestDateTime(manifest, <String>[
      'backup_created_at_local',
      'backupCreatedAtLocal',
    ]);
    schemaOrAppDataVersion = _manifestInt(manifest, <String>[
      'schema_or_app_data_version',
      'schemaOrAppDataVersion',
    ]);
    rootPath = _manifestString(manifest, <String>['root_path', 'rootPath']);
    rootSource = _manifestString(manifest, <String>[
      'root_source',
      'rootSource',
    ]);
    rootStatus = _manifestString(manifest, <String>[
      'root_status',
      'rootStatus',
    ]);

    if (manifest.isEmpty) {
      errors.add('backup_manifest.json was not found.');
    } else {
      if (backupFormatVersion == null) {
        errors.add('backup_format_version is missing or invalid.');
      }
      if (appName == null) {
        warnings.add('The backup manifest did not include an app name.');
      }
      if (createdAtUtc == null) {
        warnings.add('The backup manifest did not include a backup date.');
      }
      if (_manifestValue(manifest, <String>[
            'schema_or_app_data_version',
            'schemaOrAppDataVersion',
          ]) ==
          null) {
        warnings.add('Schema/app data version was not recorded.');
      }
    }

    final manifestJournalEntries =
        _manifestStringList(manifest, [
          'included_files',
          'includedFiles',
        ]).followedBy(
          _manifestStringList(manifest, ['required_user_database_files']),
        );
    final declaresJournal =
        manifestJournalEntries.contains(JournalBackup.archiveEntry) ||
        _manifestStringList(manifest, [
          'included_data_types',
          'includedDataTypes',
        ]).contains(_journalDataType);
    if (declaresJournal || includedFiles.contains(JournalBackup.archiveEntry)) {
      requiredFileChecks[JournalBackup.archiveEntry] = journalHasData;
    }

    if (!requiredFileChecks.values.every((value) => value)) {
      errors.add('One or more required StudyBible2 backup files are missing.');
    }
    if (optionalMediaPresent) {
      warnings.add(
        'This backup includes personal-use library/media files. Users are responsible for copyright and source-site rules, and library PDF/EPUB files should not be shared or redistributed.',
      );
    }
    if (includedFiles.isEmpty) {
      errors.add('No files were found in the backup archive.');
    }

    final includedDataTypesFromManifest = _manifestStringList(
      manifest,
      <String>['included_data_types', 'includedDataTypes'],
    );
    if (includedDataTypesFromManifest.isNotEmpty) {
      includedDataTypes
        ..clear()
        ..addAll(includedDataTypesFromManifest);
    } else {
      if (requiredFileChecks[_userDatabaseFileName] == true) {
        includedDataTypes.add('user_database');
      }
      if (requiredFileChecks[_localSettingsFileName] == true) {
        includedDataTypes.add('local_settings');
      }
      if (requiredFileChecks[_tableCountsFileName] == true) {
        includedDataTypes.add('table_counts');
      }
      if (optionalMediaPresent) {
        includedDataTypes.add('library_media');
      }
    }

    if (journalHasData && !includedDataTypes.contains(_journalDataType)) {
      includedDataTypes.add(_journalDataType);
    }

    return StudyBibleBackupInspectionResult(
      archivePath: archivePath,
      archiveName: archiveName,
      backupFormatVersion: backupFormatVersion,
      appName: appName,
      appVersion: appVersion,
      createdAtUtc: createdAtUtc,
      createdAtLocal: createdAtLocal,
      schemaOrAppDataVersion: schemaOrAppDataVersion,
      rootPath: rootPath,
      rootSource: rootSource,
      rootStatus: rootStatus,
      includedFiles: includedFiles,
      includedDataTypes: includedDataTypes,
      optionalFiles: optionalFiles,
      totalFileCount: totalFileCount,
      totalSizeBytes: totalSizeBytes,
      requiredFileChecks: requiredFileChecks,
      optionalMediaPresent: optionalMediaPresent,
      warnings: warnings,
      errors: errors,
      manifest: manifest,
    );
  }

  Future<StudyBibleBackupRestoreResult> restoreBackupArchive(
    String archivePath, {
    bool createSafetyBackup = false,
  }) => _runOperation(
    () => _restoreBackupArchive(
      archivePath,
      createSafetyBackup: createSafetyBackup,
    ),
  );

  Future<StudyBibleBackupRestoreResult> _restoreBackupArchive(
    String archivePath, {
    required bool createSafetyBackup,
  }) async {
    final inspection = await inspectBackupArchive(archivePath);
    final restoreWarnings = <String>[...inspection.warnings];
    final restoreErrors = <String>[];
    String? safetyBackupPath;
    String? targetRootPath;
    String? userDatabasePath;
    String? localSettingsPath;
    final restoredFiles = <String>[];

    if (!inspection.isPass) {
      restoreErrors.addAll(inspection.errors);
      return StudyBibleBackupRestoreResult(
        archivePath: archivePath,
        inspection: inspection,
        targetRootPath: targetRootPath,
        userDatabasePath: userDatabasePath,
        localSettingsPath: localSettingsPath,
        restoredFiles: restoredFiles,
        safetyBackupPath: safetyBackupPath,
        success: false,
        warnings: restoreWarnings,
        errors: restoreErrors,
      );
    }

    final tempParent = await getTemporaryDirectory();
    final stagingDir = Directory(
      p.join(
        tempParent.path,
        'studybible_restore_${DateTime.now().toUtc().microsecondsSinceEpoch}',
      ),
    );
    await stagingDir.create(recursive: true);

    try {
      final archiveFile = File(archivePath);
      final bytes = await archiveFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      await _extractArchiveToDirectory(
        archive: archive,
        destinationDir: stagingDir,
      );

      final stagedManifest = await _readJsonFile(
        File(p.join(stagingDir.path, _backupManifestPath)),
      );
      final stagedLocalSettings = await _readJsonFile(
        File(p.join(stagingDir.path, _localSettingsFileName)),
      );
      final stagedUserDb = File(p.join(stagingDir.path, _userDatabaseFileName));

      if (stagedManifest == null) {
        throw StateError('backup_manifest.json could not be restored.');
      }
      if (stagedLocalSettings == null) {
        throw StateError('local_settings.json could not be restored.');
      }
      if (!await stagedUserDb.exists()) {
        throw StateError('user.db could not be restored.');
      }

      final stagedJournal = File(
        p.join(stagingDir.path, JournalBackup.archiveEntry),
      );
      if (inspection.includesJournal) {
        if (!await stagedJournal.exists()) {
          throw StateError('Journal data could not be restored.');
        }
        for (final suffix in _sqliteSidecars) {
          if (await File('${stagedJournal.path}$suffix').exists()) {
            throw const FormatException(
              'The Journal backup must be a standalone database.',
            );
          }
        }
        await JournalBackup.prepareRestore(stagedJournal);
        restoreWarnings.add(
          'Reconnect saved Journal Word or PDF files before updating them.',
        );
      }

      // Recover committed WAL data in older user.db backups before any live
      // files are changed. A copied SQLite database may need its sidecars.
      await _prepareUserDatabaseForRestore(stagedUserDb);
      final root = await LibraryRootService.instance
          .accessibleLibraryRootPath();
      targetRootPath = root;
      final mediaTargets = <String, String>{};
      if (inspection.optionalFiles.isNotEmpty) {
        if (root == null) {
          throw StateError(
            'Reconnect the current Library Root to restore its files.',
          );
        }
        final canonicalRoot = await Directory(root).resolveSymbolicLinks();
        for (final relativePath in inspection.optionalFiles) {
          final target = p.join(root, relativePath);
          await _verifyMediaDestination(canonicalRoot, target);
          mediaTargets[relativePath] = target;
        }
      }

      if (createSafetyBackup) {
        final backupResult = await _createBackup();
        if (backupResult == null) {
          throw StateError('Safety backup was cancelled.');
        }
        safetyBackupPath = backupResult.backupPath;
      }

      final userPath = await SandboxBootstrap.userDatabasePath();
      userDatabasePath = userPath;
      final settingsPath = await _localSettingsFilePath();
      localSettingsPath = settingsPath;
      final currentSettings = await LocalSettingsStore.instance.load();
      // The source root and its permission grant belong to the source device.
      for (final key in _libraryRootSettingKeys) {
        stagedLocalSettings.remove(key);
        if (currentSettings.containsKey(key)) {
          stagedLocalSettings[key] = currentSettings[key];
        }
      }
      final stagedSettings = File(
        p.join(stagingDir.path, _localSettingsFileName),
      );
      await stagedSettings.writeAsString(
        const JsonEncoder.withIndent('  ').convert(stagedLocalSettings),
        flush: true,
      );

      final journal = JournalRepository.instance;
      final journalPath = inspection.includesJournal
          ? await journal.resolvedDatabasePath()
          : null;

      Future<void> installAll() async {
        final changes = <_RestoreFile>[];
        Future<void> replace(
          File source,
          String target, {
          bool sqlite = false,
        }) async {
          final change = _RestoreFile(target);
          changes.add(change);
          await change.install(
            source,
            sidecarSuffixes: sqlite ? _sqliteSidecars : [],
          );
        }

        try {
          await replace(stagedUserDb, userPath, sqlite: true);
          for (final entry in mediaTargets.entries) {
            await replace(
              File(p.join(stagingDir.path, entry.key)),
              entry.value,
            );
          }
          await replace(stagedSettings, settingsPath);
          if (journalPath != null) {
            await replace(stagedJournal, journalPath, sqlite: true);
          }
        } catch (_) {
          await _rollbackChanges(changes, restoreErrors);
          rethrow;
        }

        for (final change in changes) {
          restoredFiles.add(change.target.path);
          await change.discardRollback();
        }
        LibraryRootService.instance.invalidateCachedSelection();
      }

      await UserDatabase.instance.withClosedDatabaseForRestore(() async {
        if (journalPath == null) {
          await installAll();
        } else {
          await journal.withClosedDatabaseForRestore(installAll);
        }
      });

      return StudyBibleBackupRestoreResult(
        archivePath: archivePath,
        inspection: inspection,
        targetRootPath: targetRootPath ?? p.dirname(userPath),
        userDatabasePath: userDatabasePath,
        localSettingsPath: localSettingsPath,
        restoredFiles: restoredFiles,
        safetyBackupPath: safetyBackupPath,
        success: true,
        warnings: restoreWarnings,
        errors: restoreErrors,
      );
    } catch (error) {
      restoreErrors.add(error.toString());
      return StudyBibleBackupRestoreResult(
        archivePath: archivePath,
        inspection: inspection,
        targetRootPath: targetRootPath,
        userDatabasePath: userDatabasePath,
        localSettingsPath: localSettingsPath,
        restoredFiles: restoredFiles,
        safetyBackupPath: safetyBackupPath,
        success: false,
        warnings: restoreWarnings,
        errors: restoreErrors,
      );
    } finally {
      if (await stagingDir.exists()) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup only.
        }
      }
    }
  }

  Future<void> _extractArchiveToDirectory({
    required Archive archive,
    required Directory destinationDir,
  }) async {
    for (final entry in archive.files) {
      if (entry.isSymbolicLink) {
        throw FormatException(
          'Backup archive contains a symbolic link: ${entry.name}',
        );
      }
      if (!entry.isFile) {
        continue;
      }
      final normalizedPath = _normalizeArchivePath(entry.name);
      if (normalizedPath == null) {
        throw StateError(
          'Backup archive contains an unsafe path: ${entry.name}',
        );
      }
      final outputFile = File(p.join(destinationDir.path, normalizedPath));
      await outputFile.parent.create(recursive: true);
      await outputFile.writeAsBytes(entry.content as List<int>, flush: true);
    }
  }

  Future<void> _verifyMediaDestination(
    String canonicalRoot,
    String target,
  ) async {
    // The file and some subfolders may be new. Check their closest existing
    // parent before creating directories and following a link out of the root.
    var parent = p.dirname(target);
    while (await FileSystemEntity.type(parent, followLinks: false) ==
        FileSystemEntityType.notFound) {
      parent = p.dirname(parent);
    }
    final canonicalParent = await Directory(parent).resolveSymbolicLinks();
    if (canonicalParent != canonicalRoot &&
        !p.isWithin(canonicalRoot, canonicalParent)) {
      throw FileSystemException(
        'Backup media destination is outside the Library Root',
        target,
      );
    }
  }

  Future<void> _prepareUserDatabaseForRestore(File staged) async {
    SandboxBootstrap.ensureSqfliteInitializedOnce();
    final db = await openDatabase(staged.path, singleInstance: false);
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.single.values.single != 'ok') {
        throw const FormatException(
          'The user-data backup database is damaged.',
        );
      }
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      if (tables.isEmpty) {
        throw const FormatException(
          'The backup user database contains no tables.',
        );
      }
      final journalMode = await db.rawQuery('PRAGMA journal_mode = DELETE');
      if (journalMode.single.values.single != 'delete') {
        throw StateError(
          'The backup user database could not be made standalone.',
        );
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _rollbackChanges(
    List<_RestoreFile> changes,
    List<String> errors,
  ) async {
    for (final change in changes.reversed) {
      try {
        await change.rollback();
      } catch (error) {
        // Leave the original on disk when rollback cannot move it back.
        errors.add(
          'Could not roll back ${change.target.path}: $error. '
          'Recovery files are in ${change.staging?.path}.',
        );
      }
    }
    changes.clear();
  }

  Future<Map<String, Object?>?> _readJsonFile(File file) async {
    if (!await file.exists()) {
      return null;
    }
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
    return null;
  }

  Future<String> _localSettingsFilePath() async {
    final supportDir = await getApplicationSupportDirectory();
    return p.join(supportDir.path, 'local_settings', 'app_local_state.json');
  }

  String? _normalizeArchivePath(String pathName) {
    if (p.windows.isAbsolute(pathName) ||
        p.windows.rootPrefix(pathName).isNotEmpty) {
      return null;
    }
    final normalized = p.posix.normalize(pathName.replaceAll('\\', '/')).trim();
    if (normalized.isEmpty || normalized == '.' || normalized == '/') {
      return null;
    }
    if (normalized.startsWith('../') ||
        normalized.contains('/../') ||
        normalized == '..' ||
        p.posix.isAbsolute(normalized)) {
      return null;
    }
    return normalized;
  }

  bool _isOptionalMediaPath(String pathName) {
    final normalized = pathName.replaceAll('\\', '/');
    return _optionalMediaPrefixes.any(
      (prefix) => normalized.startsWith(prefix),
    );
  }
}

/// Stages a replacement on the destination volume and retains each original
/// until the whole restore succeeds.
class _RestoreFile {
  _RestoreFile(String path) : target = File(path);

  final File target;
  Directory? staging;
  bool _installed = false;
  final _previous = <({File target, File saved})>[];

  Future<void> install(
    File source, {
    required List<String> sidecarSuffixes,
  }) async {
    await target.parent.create(recursive: true);
    final directory = staging = await target.parent.createTemp(
      '.studybible-restore-',
    );
    final prepared = await source.copy(p.join(directory.path, 'incoming'));
    for (final suffix in ['', ...sidecarSuffixes]) {
      final destination = File('${target.path}$suffix');
      final type = await FileSystemEntity.type(
        destination.path,
        followLinks: false,
      );
      if (type == FileSystemEntityType.notFound) continue;
      if (type != FileSystemEntityType.file) {
        throw FileSystemException(
          'Restore destination is not a file',
          destination.path,
        );
      }
      final original = await destination.rename(
        p.join(directory.path, 'original$suffix'),
      );
      _previous.add((target: destination, saved: original));
    }
    await prepared.rename(target.path);
    _installed = true;
  }

  Future<void> rollback() async {
    if (_installed) await target.delete();
    for (final entry in _previous.reversed) {
      await entry.saved.rename(entry.target.path);
    }
    await discardRollback();
  }

  Future<void> discardRollback() async {
    try {
      await staging?.delete(recursive: true);
    } on FileSystemException {
      // The restore is complete. An unused rollback directory can be removed
      // later if the destination volume becomes available again.
    }
  }
}
