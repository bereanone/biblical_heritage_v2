import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'bundled_audio_installer.dart';
import 'verified_audio_download.dart';
import '../../../core/bootstrap/bundled_content_platform.dart';
import '../../../core/bootstrap/publisher_content.dart';

class BundledAudioSetup extends ChangeNotifier {
  BundledAudioSetup._();
  @visibleForTesting
  BundledAudioSetup.forTesting({
    required Future<Map<String, dynamic>> Function() loadManifest,
    required Future<void> Function(Map<String, dynamic>) install,
    Future<bool> Function(Map<String, dynamic>)? verifyInstalled,
  }) : _testManifest = loadManifest,
       _testInstall = install,
       _testReady = verifyInstalled;
  Future<Map<String, dynamic>> Function()? _testManifest;
  Future<void> Function(Map<String, dynamic>)? _testInstall;
  Future<bool> Function(Map<String, dynamic>)? _testReady;
  final Set<String> _verifiedPackages = {};

  static final instance = BundledAudioSetup._();
  bool running = false;
  bool showProgress = false;
  bool complete = false;
  DateTime? completedAt;
  String message = 'Preparing included recordings…';
  String? error;
  double? progress;
  Future<void>? _pending;

  final Set<String> _sources = {};
  Set<String> _completedSources = {};
  final Set<String> _approvedDownloads = {};
  Set<String> _completedDownloads = {};

  bool get _publisherAvailable =>
      bundledContentEnabled && !PublisherContent.instance.optionalMode;

  bool get _finishedRequests =>
      setEquals(_sources, _completedSources) &&
      setEquals(_approvedDownloads, _completedDownloads);

  static final _sourceHashPattern = RegExp(r'^[a-f0-9]{64}$');

  Future<Map<String, dynamic>> _loadManifest() async {
    if (_testManifest != null) return _testManifest!();
    final audio =
        jsonDecode(
              await rootBundle.loadString('assets/bundled_library/audio.json'),
            )
            as Map<String, dynamic>;
    // The signed shelf assets can be delivered independently of the app base.
    String extra;
    try {
      extra = await rootBundle.loadString(
        'assets/bundled_library/top_shelf_audio.json',
      );
    } on FlutterError {
      return audio;
    }
    final shelf = jsonDecode(extra) as Map<String, dynamic>;
    return {
      ...audio,
      'packages': mergeShelfPackages(
        (audio['packages'] as List).cast<Map<String, dynamic>>(),
        (shelf['packages'] as List).cast<Map<String, dynamic>>(),
      ),
    };
  }

  @visibleForTesting
  static List<Map<String, dynamic>> mergeShelfPackages(
    List<Map<String, dynamic>> base,
    List<Map<String, dynamic>> shelf,
  ) {
    final packages = {for (final package in base) package['id']: package};
    if (packages.length != base.length) {
      throw const FormatException('Duplicate base recording packages');
    }
    final added = <Object?>{};
    for (final package in shelf) {
      final id = package['id'];
      final replacement = package['replaces_sha256'];
      final previous = packages[id];
      if (!added.add(id) ||
          (previous == null
              ? replacement != null
              : replacement == null || previous['sha256'] != replacement)) {
        throw const FormatException('Invalid Top Shelf recording replacement');
      }
      packages[id] = {...package, 'provision_with_shelf': true};
    }
    return packages.values.toList();
  }

  Future<bool> hasDownloadForSource(String? hash) async {
    if (hash == null || !_sourceHashPattern.hasMatch(hash)) return false;
    final manifest = await _loadManifest();
    return (manifest['packages'] as List).any(
      (package) =>
          package['requires_source_sha256'] == hash &&
          package['delivery'] != 'assets' &&
          package['url'] is String,
    );
  }

  Future<void> ensure({Set<String>? sourceHashes}) {
    // A loading/filtering catalog is not removal of installed companions.
    // Match requested editions against the signed manifest during each pass.
    if (sourceHashes != null) {
      _sources.addAll(sourceHashes.where(_sourceHashPattern.hasMatch));
    }
    if (!_finishedRequests) complete = false;
    if ((!_publisherAvailable &&
            _testInstall == null &&
            _approvedDownloads.isEmpty) ||
        complete) {
      return Future.value();
    }
    return _pending ??= _run().whenComplete(() {
      _pending = null;
      if (!_finishedRequests) unawaited(ensure());
    });
  }

  /// A direct book opening must wait for its own recording, even when the
  /// request arrives during an earlier core-recordings pass.
  Future<void> ensureForSource(
    String? sourceHash, {
    bool download = false,
  }) async {
    if (sourceHash == null || !_sourceHashPattern.hasMatch(sourceHash)) return;
    if (download) {
      if (!await hasDownloadForSource(sourceHash)) return;
      _approvedDownloads.add(sourceHash);
    } else if (!_publisherAvailable && _testInstall == null) {
      return;
    }
    await ensure(sourceHashes: {sourceHash});
    while (!_finishedRequests && _pending != null) {
      await _pending;
    }
  }

  Future<void> _run() async {
    running = true;
    showProgress = false;
    completedAt = null;
    error = null;
    notifyListeners();
    final downloader = VerifiedAudioDownload();
    final requestedSources = Set<String>.of(_sources);
    final requestedDownloads = Set<String>.of(_approvedDownloads);
    try {
      final includeBundled = _publisherAvailable || _testInstall != null;
      final manifest = await _loadManifest();
      final configured = (manifest['packages'] as List)
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList();
      // Offline recordings must be available even when a legacy server
      // recording can no longer download.
      final packages = [
        ...configured.where((p) => p['delivery'] == 'assets'),
        ...configured.where((p) => p['delivery'] != 'assets'),
      ];
      if (packages.isEmpty ||
          packages.map((p) => p['id']).toSet().length != packages.length ||
          packages.any((p) => p['url'] == null && p['delivery'] != 'assets')) {
        throw const FormatException(
          'Recording download manifest is incomplete',
        );
      }
      packages.retainWhere((package) {
        final source = package['requires_source_sha256'];
        if (source == null) return includeBundled;
        if (package['delivery'] != 'assets') {
          return requestedDownloads.contains(source);
        }
        return includeBundled &&
            (package['provision_with_shelf'] == true ||
                requestedSources.contains(source));
      });
      final docs = _testInstall == null
          ? await getApplicationDocumentsDirectory()
          : Directory.systemTemp;
      final installer = BundledAudioInstaller(
        Directory('${docs.path}/elibrary_audio'),
        downloader,
      );
      final failures = <String>[];
      for (var i = 0; i < packages.length; i++) {
        final package = packages[i];
        final packageKey = '${package['id']}:${package['sha256']}';
        if (_verifiedPackages.contains(packageKey)) continue;
        try {
          final ready = _testReady != null
              ? await _testReady!(package)
              : _testInstall == null &&
                    await installer.verifyInstalled(package);
          if (ready) {
            _verifiedPackages.add(packageKey);
            continue;
          }
          showProgress = true;
          message =
              'Preparing ${package['title']} (${i + 1} of ${packages.length})';
          progress = null;
          notifyListeners();
          var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
          if (_testInstall != null) {
            await _testInstall!(package);
          } else if (package['delivery'] == 'assets') {
            await installer.installAssets(
              package,
              PublisherContent.instance,
              onProgress: (received, total) {
                progress = (i + received / total) / packages.length;
                message = 'Preparing included ${package['title']}…';
                notifyListeners();
              },
            );
          } else {
            await installer.install(
              package,
              onProgress: (received, total) {
                final now = DateTime.now();
                if (received != total &&
                    now.difference(lastUpdate).inMilliseconds < 250) {
                  return;
                }
                lastUpdate = now;
                progress = (i + received / total) / packages.length;
                message = received == total
                    ? 'Checking and installing ${package['title']}…'
                    : 'Downloading ${package['title']} (${i + 1} of ${packages.length})';
                notifyListeners();
              },
            );
          }
          _verifiedPackages.add(packageKey);
          if (package['replaces_sha256'] != null) {
            debugPrint('Updated shelf recording selected: $packageKey');
          }
        } catch (e, stack) {
          final title = package['title'] as String;
          debugPrint('Included recording $title: $e\n$stack');
          failures.add(title);
        }
      }
      if (failures.isNotEmpty) {
        throw StateError('Unavailable recordings: ${failures.join(', ')}');
      }
      complete =
          setEquals(requestedSources, _sources) &&
          setEquals(requestedDownloads, _approvedDownloads);
      completedAt = complete && showProgress ? DateTime.now() : null;
      progress = 1;
      message = 'Included recordings are ready.';
    } catch (e, stack) {
      debugPrint('Included audio setup: $e\n$stack');
      error =
          'Recordings are not fully installed. Check your connection and '
          'available storage, then retry. Completed downloads are kept.';
      message = 'Included recordings need attention';
    } finally {
      _completedSources = requestedSources;
      _completedDownloads = requestedDownloads;
      downloader.close();
      running = false;
      notifyListeners();
    }
  }
}
