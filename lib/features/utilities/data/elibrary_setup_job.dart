import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/user_database.dart';
import '../../library/data/library_acquisition_batch_runner.dart';
import '../../library/data/library_catalog_service.dart';
import '../../library/data/library_setup_invitation_service.dart';
import '../../reader/data/commentary_research_library_service.dart';
import 'elibrary_download_service.dart';
import 'elibrary_migration_service.dart';
import 'elibrary_storage_policy.dart';

const _sourceCleanupDeferredMessage =
    'Future-facing cleanup policy: imported works stay in eLibrary.db and only downloaded source files are eligible for removal.';

typedef ELibraryDownloadSelection = ({
  bool installBooks,
  bool installDevotionals,
  bool installCommentaries,
  bool installMiscCollections,
  bool installPamphlets,
  bool installPeriodicals,
  bool installManuscriptReleases,
  bool installEpub,
  bool installPdf,
});

/// Owns the download and preparation for the lifetime of the app process.
/// Screens can observe or cancel it without owning its lifetime.
class ELibrarySetupJob extends ChangeNotifier {
  ELibrarySetupJob._();

  static final instance = ELibrarySetupJob._();

  bool _running = false;
  bool _preparingBooks = false;
  bool _cancelRequested = false;
  bool _catalogChanged = false;
  int _completionCount = 0;
  int _preparedCount = 0;
  int _preparationTotal = 0;
  int _preparationFailures = 0;
  String? _currentTitle;
  ELibraryDownloadProgress? _progress;
  ELibraryDownloadReport? _report;
  String? _setupReportPath;
  String? _indexReportPath;
  String? _status;
  Object? _error;
  ({int indexed, int failed}) _indexResult = (indexed: 0, failed: 0);
  ({
    ELibraryDownloadSelection selection,
    ELibraryStoragePolicy storagePolicy,
    bool migrateLegacy,
    bool prepareEllenWhiteLibrary,
  })?
  _request;

  bool get running => _running;
  bool get preparingBooks => _preparingBooks;
  bool get cancelled => _cancelRequested;
  bool get canCancel => _running && !_preparingBooks && !_cancelRequested;
  bool get catalogChanged => _catalogChanged;
  int get completionCount => _completionCount;
  int get preparedCount => _preparedCount;
  int get preparationTotal => _preparationTotal;
  String? get currentTitle => _currentTitle;
  ELibraryDownloadProgress? get progress => _progress;
  ELibraryDownloadReport? get report => _report;
  String? get setupReportPath => _setupReportPath;
  String? get indexReportPath => _indexReportPath;
  String? get status => _status;
  Object? get error => _error;
  int get indexedCount => _indexResult.indexed;
  int get indexingErrors => _indexResult.failed;
  bool get needsRetry =>
      _cancelRequested ||
      _error != null ||
      (_report?.failedCount ?? 0) > 0 ||
      _indexResult.failed > 0 ||
      _preparationFailures > 0;

  void cancel() {
    if (!canCancel) return;
    _cancelRequested = true;
    _status = 'Stopping download…';
    notifyListeners();
  }

  Future<void> retry() async {
    final request = _request;
    if (request == null || !needsRetry) return;
    await start(
      selection: request.selection,
      storagePolicy: request.storagePolicy,
      migrateLegacy: request.migrateLegacy,
      prepareEllenWhiteLibrary: request.prepareEllenWhiteLibrary,
    );
  }

  Future<void> start({
    required ELibraryDownloadSelection selection,
    required ELibraryStoragePolicy storagePolicy,
    required bool migrateLegacy,
    required bool prepareEllenWhiteLibrary,
  }) async {
    if (_running) return;
    _request = (
      selection: selection,
      storagePolicy: storagePolicy,
      migrateLegacy: migrateLegacy,
      prepareEllenWhiteLibrary: prepareEllenWhiteLibrary,
    );
    _running = true;
    _preparingBooks = false;
    _cancelRequested = false;
    _catalogChanged = false;
    _preparedCount = 0;
    _preparationTotal = 0;
    _preparationFailures = 0;
    _currentTitle = null;
    _progress = null;
    _report = null;
    _setupReportPath = null;
    _indexReportPath = null;
    _error = null;
    _indexResult = (indexed: 0, failed: 0);
    _status = 'Getting your download ready…';
    notifyListeners();

    try {
      final migrationReport = migrateLegacy
          ? await LegacyELibraryMigrationService.instance.migrate(
              isCancelled: () => _cancelRequested,
            )
          : null;
      _status = null;
      final downloadReport = await ELibraryDownloadService.instance
          .runProductionSetup(
            installBooks: selection.installBooks,
            installDevotionals: selection.installDevotionals,
            installCommentaries: selection.installCommentaries,
            installMiscCollections: selection.installMiscCollections,
            installPamphlets: selection.installPamphlets,
            installPeriodicals: selection.installPeriodicals,
            installManuscriptReleases: selection.installManuscriptReleases,
            installEpub: selection.installEpub,
            installPdf: selection.installPdf,
            onProgress: (progress) {
              _progress = progress;
              notifyListeners();
            },
            isCancelled: () => _cancelRequested,
          );
      _report = downloadReport;
      _preparingBooks = true;
      _status = 'Preparing downloaded books…';
      notifyListeners();

      await LibraryCatalogService.instance.refreshManagedItemsFromDisk(
        rootPathOverride: downloadReport.destinationRoot,
      );
      _catalogChanged = true;

      final indexResult = await CommentaryResearchLibraryService.instance
          .indexLocalCatalogedEpubs(
            rootPathOverride: downloadReport.destinationRoot,
            onProgress: _updatePreparationProgress,
          );

      if (prepareEllenWhiteLibrary && !_cancelRequested) {
        final runner = LibraryAcquisitionBatchRunner.instance;
        final targets = await runner.loadPendingOfficialDownloadItems();
        if (targets.isNotEmpty) {
          _updatePreparationProgress(0, targets.length, null);
          final preparation = await runner.activate(
            targets,
            onProgress: (progress) => _updatePreparationProgress(
              progress.current,
              progress.total,
              progress.currentTitle,
            ),
          );
          _preparationFailures = preparation.failedTargets.length;
        }
        if (downloadReport.epubDownloadedCount > 0 ||
            downloadReport.skippedExistingCount > 0) {
          await LibrarySetupInvitationService.instance.markCompleted();
        }
      }
      _indexResult = (indexed: indexResult.indexed, failed: indexResult.failed);

      final passageData = await CommentaryResearchLibraryService.instance
          .loadPassage(
            bookId: 1,
            chapter: 1,
            verse: 1,
            bookName: 'Genesis',
            refresh: false,
          );
      final db = await UserDatabase.instance.database;
      final unindexedItems = await LibraryCatalogService.instance
          .listUnindexedManagedItems();
      final needsAttentionItems = await LibraryCatalogService.instance
          .listNeedsAttentionManagedItems();
      final failedRows = await db.rawQuery('''
        SELECT COUNT(*) AS count
        FROM library_items
        WHERE folder_type IN ('commentary', 'research')
          AND index_status = 'failed'
          AND deleted_at IS NULL
      ''');
      final indexingErrors = (failedRows.first['count'] as num?)?.toInt() ?? 0;
      final indexedCount = indexResult.indexed;

      final completedAt = DateTime.now().toUtc();
      final report = <String, Object?>{
        'started_at': downloadReport.startedAt.toIso8601String(),
        'completed_at': completedAt.toIso8601String(),
        'elapsed_seconds': downloadReport.elapsedSeconds,
        'selected_collections': <String>[
          if (selection.installBooks) 'EGW Books',
          if (selection.installDevotionals) 'EGW Devotionals',
          if (selection.installCommentaries) 'EGW Commentaries',
          if (selection.installMiscCollections) 'EGW Misc Collections',
          if (selection.installPamphlets) 'EGW Pamphlets',
          if (selection.installPeriodicals) 'EGW Periodicals',
          if (selection.installManuscriptReleases) 'EGW Manuscript Releases',
        ],
        'selected_formats': <String>[
          if (selection.installEpub) 'EPUB',
          if (selection.installPdf) 'PDF',
        ],
        'source_collection_urls': downloadReport.sourceCollectionUrls,
        'destination_root': downloadReport.destinationRoot,
        'total_links_discovered': downloadReport.totalLinksDiscovered,
        'epub_downloaded_count': downloadReport.epubDownloadedCount,
        'pdf_downloaded_count': downloadReport.pdfDownloadedCount,
        'skipped_existing_count': downloadReport.skippedExistingCount,
        'unavailable_count': downloadReport.unavailableCount,
        'failed_count': downloadReport.failedCount,
        'indexed_count': indexedCount,
        'indexing_errors': indexingErrors,
        'unindexed_item_count': unindexedItems.length,
        'unindexed_items': unindexedItems
            .map(
              (item) => {
                'id': item.id,
                'title': item.displayTitle,
                'collection_name': item.collectionName,
                'relative_path': item.relativePath,
                'index_status': item.indexStatus,
              },
            )
            .toList(growable: false),
        'needs_attention_count': needsAttentionItems.length,
        'needs_attention_items': needsAttentionItems
            .map(
              (item) => {
                'id': item.id,
                'title': item.displayTitle,
                'file_name': item.fileName,
                'collection_name': item.collectionName,
                'relative_path': item.relativePath,
                'index_status': item.indexStatus,
                'reason': item.indexError,
              },
            )
            .toList(growable: false),
        'cancelled': _cancelRequested,
        'canonical_preparation_failures': _preparationFailures,
        'auto_index_result': {
          'indexed': indexResult.indexed,
          'skipped': indexResult.skipped,
          'failed': indexResult.failed,
        },
        'migration_report_path': migrationReport?.reportFilePath,
        'source_cleanup_policy': storagePolicy.name,
        'source_cleanup_policy_label': storagePolicy.label,
        'source_cleanup_status': _sourceCleanupDeferredMessage,
        'source_files_downloaded': downloadReport.filesDownloaded.length,
        'source_files_retained':
            downloadReport.filesDownloaded.length +
            downloadReport.filesSkipped.length,
        'source_files_removed_after_import': 0,
        'source_files_not_removed_because_import_not_verified':
            downloadReport.filesDownloaded.length +
            downloadReport.filesSkipped.length,
        // Source cleanup is future-facing here; imported works already live in
        // eLibrary.db and only downloaded source files can be removed.
        'files_downloaded': downloadReport.filesDownloaded
            .map((item) => item.toJson())
            .toList(growable: false),
        'files_skipped': downloadReport.filesSkipped
            .map((item) => item.toJson())
            .toList(growable: false),
        'files_unavailable': downloadReport.filesUnavailable
            .map((item) => item.toJson())
            .toList(growable: false),
        'failures': downloadReport.failures
            .map((item) => item.toJson())
            .toList(growable: false),
        'destination_folders': downloadReport.destinationFolders,
        'download_report_path': downloadReport.reportFilePath,
        'cleanup_report_path': null,
        'index_report_path': passageData.indexReportPath,
      };

      final reportPath = p.join(
        downloadReport.destinationRoot,
        'download_reports',
        'production_elibrary_setup_${_timestamp(completedAt)}.json',
      );
      final reportFile = File(reportPath);
      await reportFile.parent.create(recursive: true);
      await reportFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(report),
      );

      _setupReportPath = reportPath;
      _indexReportPath = passageData.indexReportPath;
    } catch (error, stack) {
      _error = error;
      debugPrint('eLibrary download or preparation failed: $error\n$stack');
    } finally {
      _running = false;
      _preparingBooks = false;
      _completionCount++;
      notifyListeners();
    }
  }

  void _updatePreparationProgress(int completed, int total, String? title) {
    _preparedCount = completed;
    _preparationTotal = total;
    _currentTitle = title;
    notifyListeners();
  }

  String _timestamp(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}${two(value.month)}${two(value.day)}_${two(value.hour)}${two(value.minute)}${two(value.second)}';
  }
}
