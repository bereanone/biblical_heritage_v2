import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/elibrary_database.dart';
import '../../utilities/data/pioneer_capture_folder_metadata.dart';
import 'canonical_activation.dart';
import 'library_acquisition_orchestrator.dart';
import 'top_shelf_catalog.dart';
import 'user_epub_import_service.dart';
import 'verified_audio_download.dart';

enum TopShelfStage { queued, downloading, importing, installed, failed }

class TopShelfProgress {
  const TopShelfProgress(
    this.stage, {
    this.received = 0,
    this.total = 0,
    this.libraryItemId,
    this.message,
  });

  final TopShelfStage stage;
  final int received, total;
  final String? libraryItemId, message;
}

typedef TopShelfFetch =
    Future<void> Function(
      Uri url,
      File destination,
      TopShelfAsset asset,
      Map<String, String> headers,
      void Function(int received, int total) onProgress,
    );

/// Copies a verified EPUB into the Library Root and prepares it for reading.
/// Returns the library item id.
typedef TopShelfImport = Future<String> Function(File epub, TopShelfBook book);
typedef TopShelfInstallCover =
    Future<void> Function(File cover, String libraryItemId, String digest);

/// Downloads approved Top Shelf editions one at a time while the app runs.
/// The queue and finished books are saved, and a partial file resumes by
/// range, so closing the app or losing the network never restarts a book.
/// The OS may pause this work whenever the app is not in the foreground.
class TopShelfDownloads extends ChangeNotifier {
  TopShelfDownloads({
    Future<Directory?> Function()? endpointFolder,
    Future<Directory> Function()? stagingFolder,
    Future<List<int>> Function(Uri url, Map<String, String> headers)? read,
    TopShelfFetch? fetch,
    TopShelfImport? import,
    TopShelfInstallCover? installCover,
    Future<bool> Function(String itemId, String digest)? hasEdition,
  }) : _endpointFolder = endpointFolder ?? _defaultEndpointFolder,
       _stagingFolder = stagingFolder ?? _defaultStagingFolder,
       _read = read ?? _readSmall,
       _fetch = fetch ?? _verifiedFetch,
       _import = import ?? _importIntoLibrary,
       _installCover = installCover ?? _saveReviewedCover,
       _hasEdition = hasEdition ?? _matchesBookEdition;

  static final instance = TopShelfDownloads();

  static const _queueKey = 'top_shelf_v2_queue';
  static const _installedKey = 'top_shelf_v2_installed';
  static const _coverKey = 'top_shelf_reviewed_covers';

  final Future<Directory?> Function() _endpointFolder;
  final Future<Directory> Function() _stagingFolder;
  final Future<List<int>> Function(Uri, Map<String, String>) _read;
  final TopShelfFetch _fetch;
  final TopShelfImport _import;
  final TopShelfInstallCover _installCover;
  final Future<bool> Function(String itemId, String digest) _hasEdition;

  TopShelfCatalog? catalog;
  String? catalogProblem;
  bool loading = false;
  final Map<String, TopShelfProgress> progress = {};
  TopShelfEndpoint? _endpoint;
  bool _running = false;

  bool get running => _running;
  bool get configured => _endpoint != null;

  int get installedCount => progress.values
      .where((entry) => entry.stage == TopShelfStage.installed)
      .length;

  static Future<Iterable<String>> installedLibraryItemIds() async {
    try {
      return _installed(await SharedPreferences.getInstance()).values;
    } on Object {
      // A preferences failure must leave the saved shelf available.
      return const [];
    }
  }

  /// Loads the saved state and the reviewed catalog. Never throws; the reason
  /// a catalog is unavailable is kept in [catalogProblem].
  Future<void> load() async {
    if (loading) return;
    loading = true;
    catalogProblem = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final installed = _installed(prefs);
      for (final entry in installed.entries) {
        progress[entry.key] = TopShelfProgress(
          TopShelfStage.installed,
          libraryItemId: entry.value,
        );
      }
      for (final id in prefs.getStringList(_queueKey) ?? const <String>[]) {
        progress.putIfAbsent(
          id,
          () => const TopShelfProgress(TopShelfStage.queued),
        );
      }
      _endpoint = await TopShelfEndpoint.load(await _endpointFolder());
      final url = _endpoint?.resolve('catalog.json');
      if (url == null) {
        catalogProblem =
            'Top Shelf downloads are not open to this build yet. Books you '
            'already installed stay available.';
      } else {
        catalog = TopShelfCatalog.verify(await _read(url, _endpoint!.headers));
        for (final book in catalog!.books) {
          final itemId = installed[book.id];
          final digest = book.book?.sha256;
          if (itemId == null || digest == null) continue;
          try {
            if (!await _hasEdition(itemId, digest)) {
              if (progress[book.id]?.stage == TopShelfStage.installed) {
                progress.remove(book.id);
              }
              continue;
            }
            await _applyReviewedCover(book, itemId, prefs);
          } on Object {
            // Keep a previously installed EPUB readable while the cover retries.
          }
        }
      }
    } on FormatException catch (error) {
      catalogProblem = error.message;
    } on Object {
      catalogProblem =
          'The Top Shelf catalog could not be reached. Check the connection '
          'and try again.';
    } finally {
      loading = false;
      notifyListeners();
    }
    if (catalog != null) unawaited(_drain());
  }

  Future<void> request(TopShelfBook book) async {
    if (!book.available) return;
    final state = progress[book.id]?.stage;
    if (state == TopShelfStage.installed ||
        state == TopShelfStage.downloading ||
        state == TopShelfStage.importing) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final queue = prefs.getStringList(_queueKey) ?? <String>[];
    if (!queue.contains(book.id)) {
      await prefs.setStringList(_queueKey, [...queue, book.id]);
    }
    progress[book.id] = const TopShelfProgress(TopShelfStage.queued);
    notifyListeners();
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_running || catalog == null || _endpoint == null) return;
    _running = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      while (true) {
        final queue = prefs.getStringList(_queueKey) ?? const <String>[];
        final next = queue
            .map((id) => catalog!.books.where((b) => b.id == id).firstOrNull)
            .whereType<TopShelfBook>()
            .where((b) => progress[b.id]?.stage == TopShelfStage.queued)
            .firstOrNull;
        if (next == null) break;
        await _install(next, prefs);
      }
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  Future<void> _install(TopShelfBook book, SharedPreferences prefs) async {
    final asset = book.book!;
    final url = _endpoint!.resolve(asset.path);
    final staging = await _stagingFolder();
    final epub = File('${staging.path}/${_fileName(book)}');
    try {
      if (url == null)
        throw const FormatException('No read link for this book');
      progress[book.id] = TopShelfProgress(
        TopShelfStage.downloading,
        total: asset.bytes,
      );
      notifyListeners();
      await _fetch(url, epub, asset, _endpoint!.headers, (received, total) {
        progress[book.id] = TopShelfProgress(
          TopShelfStage.downloading,
          received: received,
          total: total,
        );
        notifyListeners();
      });
      progress[book.id] = const TopShelfProgress(TopShelfStage.importing);
      notifyListeners();
      final id = await _import(epub, book);
      await _applyReviewedCover(book, id, prefs);
      await prefs.setString(
        _installedKey,
        jsonEncode({..._installed(prefs), book.id: id}),
      );
      await _dequeue(prefs, book.id);
      progress[book.id] = TopShelfProgress(
        TopShelfStage.installed,
        libraryItemId: id,
      );
      if (await epub.exists()) await epub.delete();
    } on Object catch (error) {
      // The partial file stays for a ranged resume; the book stays queued in
      // storage so the next app start can continue it.
      progress[book.id] = TopShelfProgress(
        TopShelfStage.failed,
        message: error is FormatException
            ? error.message
            : 'Paused: the download stopped. Tap Resume to continue.',
      );
    }
    notifyListeners();
  }

  Future<void> _applyReviewedCover(
    TopShelfBook book,
    String itemId,
    SharedPreferences prefs,
  ) async {
    final asset = book.cover;
    if (asset == null) return;
    final receipt = '$itemId:${asset.sha256}';
    final applied = prefs.getStringList(_coverKey) ?? [];
    if (applied.contains(receipt)) return;

    final url = _endpoint?.resolve(asset.path);
    if (url == null) throw const FormatException('No read link for this cover');
    final staging = await _stagingFolder();
    final extension = switch (asset.mediaType) {
      'image/jpeg' => 'jpg',
      'image/webp' => 'webp',
      _ => 'png',
    };
    final file = File('${staging.path}/${asset.sha256}.$extension');
    await _fetch(url, file, asset, _endpoint!.headers, (_, _) {});
    await _installCover(file, itemId, asset.sha256);
    if (!await prefs.setStringList(_coverKey, [
      for (final previous in applied)
        if (!previous.startsWith('$itemId:')) previous,
      receipt,
    ])) {
      throw const FormatException('The reviewed cover could not be saved');
    }
    if (await file.exists()) await file.delete();
  }

  static Future<bool> _matchesBookEdition(String id, String digest) async {
    final db = await ELibraryDatabase.instance.database;
    final rows = await db.query(
      'library_items',
      columns: const ['source_work_id'],
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    return rows.firstOrNull?['source_work_id'] == 'user_epub_sha256_$digest';
  }

  static Future<void> _saveReviewedCover(
    File cover,
    String itemId,
    String digest,
  ) async {
    final path = await cachePioneerCaptureCoverPath(
      coverPath: cover.path,
      itemId: '$itemId-${digest.substring(0, 12)}',
    );
    if (path == null || path == cover.path) {
      throw const FormatException('The library could not save the cover');
    }
    final database = await ELibraryDatabase.instance.database;
    await database.update(
      'library_items',
      {'cover_path': path},
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Retries every paused book that is still queued.
  void resume() {
    for (final entry in progress.entries.toList()) {
      if (entry.value.stage == TopShelfStage.failed) {
        progress[entry.key] = const TopShelfProgress(TopShelfStage.queued);
      }
    }
    notifyListeners();
    if (catalog == null) {
      unawaited(load());
    } else {
      unawaited(_drain());
    }
  }

  Future<void> _dequeue(SharedPreferences prefs, String id) =>
      prefs.setStringList(_queueKey, [
        for (final queued in prefs.getStringList(_queueKey) ?? const <String>[])
          if (queued != id) queued,
      ]);

  static Map<String, String> _installed(SharedPreferences prefs) {
    try {
      final raw = jsonDecode(prefs.getString(_installedKey) ?? '{}');
      return {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.key is String && e.value is String)
              e.key as String: e.value as String,
      };
    } on FormatException {
      return {};
    }
  }

  static String _fileName(TopShelfBook book) {
    final base = book.title
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), ' ')
        .trim()
        .replaceAll(' ', '_');
    return '${base.isEmpty ? 'book' : base}.epub';
  }

  static Future<Directory?> _defaultEndpointFolder() async => Platform.isAndroid
      ? await getExternalStorageDirectory()
      : await getApplicationSupportDirectory();

  static Future<Directory> _defaultStagingFolder() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/top_shelf_downloads',
    );
    return dir.create(recursive: true);
  }

  static Future<List<int>> _readSmall(
    Uri url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(url)
          .timeout(const Duration(seconds: 30));
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Catalog read failed (${response.statusCode})');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        bytes.addAll(chunk);
        if (bytes.length > 1 << 20)
          throw const FormatException('Catalog too large');
      }
      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _verifiedFetch(
    Uri url,
    File destination,
    TopShelfAsset asset,
    Map<String, String> headers,
    void Function(int, int) onProgress,
  ) async {
    final transfer = VerifiedAudioDownload();
    try {
      await transfer.fetch(
        url: url,
        destination: destination,
        bytes: asset.bytes,
        digest: asset.sha256,
        headers: headers,
        onProgress: onProgress,
      );
    } finally {
      transfer.close();
    }
  }

  static Future<String> _importIntoLibrary(File epub, TopShelfBook book) async {
    final imported = await UserEpubImportService.instance.copyIntoLibrary(
      epub.path,
    );
    final outcome = await LibraryAcquisitionOrchestrator.instance
        .prepareExistingEpub(
          libraryItemId: imported.libraryItemId,
          relativePath: imported.relativePath,
        );
    if (outcome.phase != LibraryAcquisitionPhase.ready) {
      throw FormatException(outcome.userSummary);
    }
    return imported.libraryItemId;
  }
}
