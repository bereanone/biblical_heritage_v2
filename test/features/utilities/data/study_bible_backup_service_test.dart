import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:studybible2/core/bootstrap/library_root_service.dart';
import 'package:studybible2/core/bootstrap/local_settings_store.dart';
import 'package:studybible2/core/bootstrap/sandbox_bootstrap.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/utilities/data/study_bible_backup_service.dart';

Future<File> _writeBackupArchive({
  required Directory directory,
  required Map<String, Object> files,
  Map<String, Object?>? manifest,
}) async {
  final stagingDir = Directory(p.join(directory.path, 'staging'))
    ..createSync(recursive: true);
  for (final entry in files.entries) {
    final file = File(p.join(stagingDir.path, entry.key));
    await file.parent.create(recursive: true);
    final value = entry.value;
    if (value is List<int>) {
      await file.writeAsBytes(value, flush: true);
    } else {
      await file.writeAsString(value as String, flush: true);
    }
  }
  if (manifest != null) {
    final manifestFile = File(p.join(stagingDir.path, 'backup_manifest.json'));
    await manifestFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(manifest),
      flush: true,
    );
  }
  final archivePath = p.join(directory.path, 'backup.zip');
  final encoder = ZipFileEncoder();
  await encoder.zipDirectory(stagingDir, filename: archivePath);
  return File(archivePath);
}

class _BackupPathProvider extends PathProviderPlatform {
  _BackupPathProvider(this.sandbox);
  final Directory sandbox;

  @override
  Future<String> getApplicationSupportPath() async =>
      p.join(sandbox.path, 'support');

  @override
  Future<String> getApplicationDocumentsPath() async =>
      p.join(sandbox.path, 'documents');

  @override
  Future<String> getTemporaryPath() async => sandbox.path;
}

class _BackupPicker extends FilePicker {
  _BackupPicker(this.destination);
  final String destination;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => destination;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('inspectBackupArchive validates a StudyBible2 backup', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'studybible_backup_valid_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final archive = await _writeBackupArchive(
      directory: tempDir,
      manifest: <String, Object?>{
        'backup_format_version': 2,
        'app_name': 'Biblical Heritage',
        'app_version': '1.0.0+1',
        'backup_created_at_utc': '2026-06-12T12:00:00Z',
        'backup_created_at_local': '2026-06-12T08:00:00.000',
        'schema_or_app_data_version': 42,
        'root_path': '/tmp/studybible',
        'root_source': 'User-selected',
        'root_status': 'Confirmed Library Root selected.',
        'included_data_types': <String>[
          'user_database',
          'local_settings',
          'table_counts',
          'library_media',
        ],
        'included_files': <String>[
          'backup_manifest.json',
          'user.db',
          'local_settings.json',
          'table_counts.json',
          'Media/example.pdf',
        ],
        'required_user_database_files': <String>['user.db'],
        'optional_library_media_included': true,
        'optional_library_media_files': <String>['Media/example.pdf'],
      },
      files: <String, String>{
        'user.db': 'sqlite placeholder',
        'local_settings.json': '{"theme":"dark"}',
        'table_counts.json': '{"table_counts":{"notes":1}}',
        'Media/example.pdf': '%PDF-1.4',
      },
    );

    final inspection = await StudyBibleBackupService.instance
        .inspectBackupArchive(archive.path);

    expect(inspection.isPass, isTrue);
    expect(inspection.backupFormatVersion, 2);
    expect(inspection.appName, 'Biblical Heritage');
    expect(inspection.requiredFileChecks['user.db'], isTrue);
    expect(inspection.optionalMediaPresent, isTrue);
    expect(inspection.includedDataTypes, contains('library_media'));
    expect(inspection.warnings, isNotEmpty);
    expect(inspection.userFacingFailureMessage(), isNull);
  });

  test('inspectBackupArchive fails when user.db is missing', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'studybible_backup_invalid_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final archive = await _writeBackupArchive(
      directory: tempDir,
      manifest: <String, Object?>{
        'backup_format_version': 2,
        'app_name': 'Biblical Heritage',
        'app_version': '1.0.0+1',
        'backup_created_at_utc': '2026-06-12T12:00:00Z',
        'backup_created_at_local': '2026-06-12T08:00:00.000',
        'schema_or_app_data_version': 42,
        'included_data_types': <String>['local_settings', 'table_counts'],
        'included_files': <String>[
          'backup_manifest.json',
          'local_settings.json',
          'table_counts.json',
        ],
      },
      files: <String, String>{
        'local_settings.json': '{"theme":"dark"}',
        'table_counts.json': '{"table_counts":{"notes":1}}',
      },
    );

    final inspection = await StudyBibleBackupService.instance
        .inspectBackupArchive(archive.path);

    expect(inspection.isPass, isFalse);
    expect(inspection.requiredFileChecks['user.db'], isFalse);
    expect(inspection.errors, isNotEmpty);
    expect(
      inspection.userFacingFailureMessage(),
      'This backup cannot be restored because required user-data files are missing.',
    );
  });

  test(
    'inspectBackupArchive explains a random ZIP without a manifest',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'studybible_backup_nomani_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final archive = await _writeBackupArchive(
        directory: tempDir,
        files: <String, String>{'README.txt': 'not a studybible backup'},
      );

      final inspection = await StudyBibleBackupService.instance
          .inspectBackupArchive(archive.path);

      expect(inspection.isPass, isFalse);
      expect(
        inspection.userFacingFailureMessage(),
        'This does not appear to be a StudyBible2 backup file.',
      );
      expect(
        inspection.toDiagnosticText(),
        contains(
          'Reason: This does not appear to be a StudyBible2 backup file.',
        ),
      );
    },
  );
  group('Journal backup and restore', () {
    final service = StudyBibleBackupService.instance;
    final journal = JournalRepository.instance;
    final user = UserDatabase.instance;
    final settings = LocalSettingsStore.instance;
    late Directory sandbox;

    setUp(() async {
      sandbox = await Directory.systemTemp.createTemp('journal-backup-');
      final originalProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _BackupPathProvider(sandbox);
      LibraryRootService.instance.invalidateCachedSelection();
      FilePicker.platform = _BackupPicker(p.join(sandbox.path, 'saved.zip'));
      PackageInfo.setMockInitialValues(
        appName: 'Biblical Heritage',
        packageName: 'test.journal.backup',
        version: '2.0.6',
        buildNumber: '161',
        buildSignature: '',
      );

      addTearDown(() async {
        await journal.withClosedDatabaseForRestore(() async {});
        await user.close();
        LibraryRootService.instance.invalidateCachedSelection();
        PathProviderPlatform.instance = originalProvider;
        await sandbox.delete(recursive: true);
      });

      final db = await user.database;
      await db.execute('CREATE TABLE backup_test_marker (label TEXT)');
      await db.insert('backup_test_marker', {'label': 'backed up'});
    });

    Future<File> legacyArchive({Map<String, Object> extra = const {}}) async {
      final backup = (await service.createBackup())!;
      final zip = ZipDecoder().decodeBytes(
        await File(backup.backupPath).readAsBytes(),
      );
      return _writeBackupArchive(
        directory: sandbox,
        manifest: {
          'backup_format_version': 2,
          'app_name': 'Biblical Heritage',
          'root_path': p.join(sandbox.path, 'previous-device-root'),
        },
        files: {
          'user.db': zip.findFile('user.db')!.content,
          'table_counts.json': '{}',
          'local_settings.json': jsonEncode({
            'theme': 'backed up',
            'library_root_path': p.join(sandbox.path, 'previous-device-root'),
            'library_root_bookmark': 'old root grant',
            'library_root_source': 'user_selected',
          }),
          ...extra,
        },
      );
    }

    Future<void> markCurrentData() async {
      await (await user.database).update('backup_test_marker', {
        'label': 'current',
      });
      await settings.save({...await settings.load(), 'theme': 'current'});
    }

    Future<Object?> userMarker() async => (await (await user.database).query(
      'backup_test_marker',
    )).single['label'];

    test(
      'round trips Journal and committed WAL rows through a real archive',
      () async {
        final source = await journal.database;
        await source.rawQuery('PRAGMA journal_mode = WAL');
        await source.rawQuery('PRAGMA wal_autocheckpoint = 0');
        final sourcePath = await journal.resolvedDatabasePath();
        final day = DateTime(2026, 11, 17);
        const grant = 'native-sensitive-grant';
        final reference = jsonEncode({
          'name': 'Study.docx',
          'fingerprint': 'content fingerprint',
          'bookmark': grant,
          'path': '/Other device/Study.docx',
        });
        await journal.createFolder('Personal');
        final folder = (await journal.folders()).single;
        final note = await journal.create(
          title: 'Lesson notes',
          html: '<p>Committed in the WAL.</p>',
          folderId: folder.id,
          context: JournalContext.verse(1, 1, 1, 'Genesis 1:1'),
          wordOriginal: reference,
          originalSnapshot: 'original snapshot',
        );
        await journal.saveLessonAnnotation(
          note.id,
          JournalLessonAnnotation(
            date: day,
            block: 2,
            kind: JournalAnnotationKind.answer,
            anchor: 'Question',
            text: 'My answer',
          ),
        );
        await journal.saveLessonReading('2026-11-17', 'Weekly lesson', 'Study');
        await journal.saveLayout({'sidebarWidth': 300});
        final trash = await journal.create(title: 'Trashed note');
        await journal.moveToTrash(trash.id);
        expect(await File('$sourcePath-wal').length(), greaterThan(0));

        final backup = (await service.createBackup())!;
        expect(backup.includedFiles, contains('journal.sqlite'));
        final zip = ZipDecoder().decodeBytes(
          await File(backup.backupPath).readAsBytes(),
        );
        expect(zip.findFile('journal.sqlite-wal'), isNull);
        final data = zip.findFile('journal.sqlite')!.content;
        expect(latin1.decode(data), isNot(contains(grant)));
        expect(latin1.decode(data), isNot(contains('/Other device')));
        expect(await journal.wordOriginal(note.id), reference);

        await markCurrentData();
        await journal.create(title: 'Only in the current Journal');
        final restored = await service.restoreBackupArchive(backup.backupPath);
        expect(restored.success, isTrue, reason: restored.errors.join('\n'));
        expect(restored.inspection.includesJournal, isTrue);
        expect(restored.restoredFiles, contains(sourcePath));
        expect(await userMarker(), 'backed up');
        expect((await journal.list()).single.id, note.id);
        expect((await journal.get(note.id)).html, note.html);
        expect((await journal.get(note.id)).folderId, folder.id);
        expect((await journal.folders()).single.name, 'Personal');
        expect((await journal.listTrash()).single.id, trash.id);
        expect(
          (await journal.recovery(note.id)).single['document_snapshot'],
          'original snapshot',
        );
        expect((await journal.layout())['sidebarWidth'], 300);
        expect(await journal.savedLessonReading('2026-11-17'), 'Study');
        expect(
          (await journal.lessonAnnotations(note.id)).single.text,
          'My answer',
        );
        expect(
          (await journal.contexts(note.id)).map((link) => link.key),
          containsAll(['verse:1:1:1', 'lesson:2026-11-17']),
        );
        expect(jsonDecode((await journal.wordOriginal(note.id))!), {
          'name': 'Study.docx',
          'fingerprint': 'content fingerprint',
          'needsSelection': true,
        });
      },
    );

    test(
      'restores an older archive into the current root and keeps Journal',
      () async {
        final note = await journal.create(title: 'Existing Journal');
        final userPath = await SandboxBootstrap.userDatabasePath();
        final root = p.dirname(userPath);
        final archive = await legacyArchive(
          extra: {'PDFs/book.pdf': '%PDF-1.4 old backup file'},
        );
        final rootKeys = {
          'library_root_path': root,
          'library_root_source': 'default_app',
        };
        await settings.save({...await settings.load(), ...rootKeys});
        LibraryRootService.instance.invalidateCachedSelection();
        await markCurrentData();

        final result = await service.restoreBackupArchive(archive.path);
        expect(result.success, isTrue, reason: result.errors.join('\n'));
        expect(result.inspection.includesJournal, isFalse);
        expect(result.userDatabasePath, userPath);
        expect((await journal.list()).single.id, note.id);
        expect(await userMarker(), 'backed up');
        final restoredSettings = await settings.load();
        expect(restoredSettings['theme'], 'backed up');
        expect(restoredSettings['library_root_bookmark'], isNull);
        for (final key in rootKeys.keys) {
          expect(restoredSettings[key], rootKeys[key]);
        }
        expect(
          await File(p.join(root, 'PDFs', 'book.pdf')).readAsString(),
          '%PDF-1.4 old backup file',
        );
        expect(
          Directory(p.join(sandbox.path, 'previous-device-root')).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'rejects media paths whose parent resolves outside the current root',
      () async {
        final root = p.dirname(await SandboxBootstrap.userDatabasePath());
        final outside = await Directory(
          p.join(sandbox.path, 'outside'),
        ).create();
        await Link(p.join(root, 'PDFs')).create(outside.path);
        final archive = await legacyArchive(
          extra: {'PDFs/new.pdf': '%PDF-1.4 archived file'},
        );
        await markCurrentData();
        final result = await service.restoreBackupArchive(archive.path);
        expect(result.success, isFalse);
        expect(result.errors.single, contains('outside the Library Root'));
        expect(result.restoredFiles, isEmpty);
        expect(await userMarker(), 'current');
        expect((await settings.load())['theme'], 'current');
        expect(await outside.list().toList(), isEmpty);
      },
      skip: Platform.isWindows,
    );

    test(
      'rejects an unreadable Journal before modifying current data',
      () async {
        final note = await journal.create(title: 'Existing Journal');
        final archive = await legacyArchive(
          extra: {'journal.sqlite': 'damaged SQLite'},
        );
        await markCurrentData();
        final result = await service.restoreBackupArchive(archive.path);
        expect(result.success, isFalse);
        expect(result.errors, isNotEmpty);
        expect(result.restoredFiles, isEmpty);
        expect(await userMarker(), 'current');
        expect((await settings.load())['theme'], 'current');
        expect((await journal.list()).single.id, note.id);
      },
    );

    test(
      'creates a Journal safety backup before replacing current data',
      () async {
        final archived = await journal.create(title: 'Archived note');
        final backup = (await service.createBackup())!;
        final current = await journal.create(title: 'Current note');
        final safetyPath = p.join(sandbox.path, 'before-restore.zip');
        FilePicker.platform = _BackupPicker(safetyPath);

        final restored = await service.restoreBackupArchive(
          backup.backupPath,
          createSafetyBackup: true,
        );
        expect(restored.success, isTrue, reason: restored.errors.toString());
        expect(restored.safetyBackupPath, safetyPath);
        expect((await journal.list()).single.id, archived.id);

        final recovered = await service.restoreBackupArchive(safetyPath);
        expect(recovered.success, isTrue, reason: recovered.errors.toString());
        expect(
          (await journal.list()).map((note) => note.id),
          unorderedEquals([archived.id, current.id]),
        );
      },
    );

    test(
      'rolls back prior replacements when Journal placement fails',
      () async {
        await journal.create(title: 'Backed-up Journal');
        final backup = (await service.createBackup())!;
        await markCurrentData();
        final current = await journal.create(title: 'Current Journal');
        final journalPath = await journal.resolvedDatabasePath();
        final blocker = Directory('$journalPath-shm')..createSync();
        final result = await service.restoreBackupArchive(backup.backupPath);
        expect(result.success, isFalse);
        expect(
          result.errors.join('\n'),
          contains('Restore destination is not a file'),
        );
        expect(result.restoredFiles, isEmpty);
        expect(await userMarker(), 'current');
        expect((await settings.load())['theme'], 'current');
        expect((await journal.get(current.id)).title, 'Current Journal');
        expect(blocker.existsSync(), isTrue);
      },
    );
  });
}
