import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../features/library/data/verified_audio_download.dart';

enum OptionalDownloadPhase {
  available,
  downloading,
  installing,
  paused,
  failed,
  ready,
}

/// A user-started, resumable queue. Preparing the core app never starts network
/// traffic. Only a complete pinned set is handed to the library installer.
class OptionalPublisherDownload extends ChangeNotifier {
  OptionalPublisherDownload({
    required this.config,
    required this.directory,
    required this.onVerified,
    this.onActivate,
    VerifiedAudioDownload Function()? transport,
  }) : _transport = transport ?? VerifiedAudioDownload.new {
    final raw = config['files'];
    if (raw is! Map || raw.isEmpty) {
      throw const FormatException('Empty optional library');
    }
    for (final entry in raw.entries) {
      final key = entry.key;
      final row = entry.value;
      if (key is! String ||
          !key.startsWith('assets/') ||
          key.contains('..') ||
          key.contains('\\') ||
          row is! List ||
          row.length != 2 ||
          row[0] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(row[0]) ||
          row[1] is! int ||
          row[1] <= 0) {
        throw const FormatException('Invalid optional library file');
      }
      files[key] = (sha: row[0] as String, bytes: row[1] as int);
    }
    for (final entry in files.entries) {
      final row = entry.value;
      final previous = objects[row.sha];
      if (previous != null && previous.bytes != row.bytes) {
        throw const FormatException('Conflicting object sizes');
      }
      final suffix = entry.key.endsWith('.m4a')
          ? '.m4a'
          : previous?.suffix ?? '';
      objects[row.sha] = (bytes: row.bytes, suffix: suffix);
    }
    final ordered = files.keys.toList()..sort();
    indexHash = sha256
        .convert(
          utf8.encode(
            jsonEncode({
              for (final k in ordered) k: [files[k]!.sha, files[k]!.bytes],
            }),
          ),
        )
        .toString();
    final base = Uri.tryParse(config['base']?.toString() ?? '');
    if (base == null ||
        base.host.isEmpty ||
        (base.scheme != 'https' &&
            !(base.scheme == 'http' &&
                ['127.0.0.1', 'localhost'].contains(base.host)))) {
      throw const FormatException(
        'Optional library needs a secure download address',
      );
    }
    baseUrl = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
  }

  final Map config;
  final Directory directory;
  final void Function(Map<String, File>) onVerified;
  Future<void> Function()? onActivate;
  final VerifiedAudioDownload Function() _transport;
  final files = <String, ({String sha, int bytes})>{};
  final objects = <String, ({int bytes, String suffix})>{};
  late final String indexHash;
  late final Uri baseUrl;
  OptionalDownloadPhase phase = OptionalDownloadPhase.available;
  int receivedBytes = 0;
  int completedFiles = 0;
  String? error;
  bool requested = false;
  bool _pauseRequested = false;
  VerifiedAudioDownload? _active;
  Future<void>? _pending;
  DateTime _lastNotification = DateTime.fromMillisecondsSinceEpoch(0);
  Map<String, File> _installed = {};
  Map<String, File> get installed => Map.unmodifiable(_installed);
  int get totalBytes => objects.values.fold(0, (sum, row) => sum + row.bytes);
  double get progress =>
      totalBytes == 0 ? 0 : (receivedBytes / totalBytes).clamp(0, 1);
  bool get running =>
      phase == OptionalDownloadPhase.downloading ||
      phase == OptionalDownloadPhase.installing;
  bool get ready => phase == OptionalDownloadPhase.ready;
  File get _receipt => File('${directory.path}/optional-receipt.json');
  File get _queue => File('${directory.path}/optional-queue.json');
  File objectFile(String sha) =>
      File('${directory.path}/$sha${objects[sha]!.suffix}');

  Future<void> prepare() async {
    await directory.create(recursive: true);
    try {
      final receipt = jsonDecode(await _receipt.readAsString()) as Map;
      if (receipt['index'] == indexHash) {
        final stamps = receipt['objects'] as Map;
        final verified = <String, File>{};
        for (final entry in objects.entries) {
          final file = objectFile(entry.key);
          final stat = await file.stat();
          if (stat.type != FileSystemEntityType.file ||
              stat.size != entry.value.bytes ||
              stamps[entry.key] != stat.modified.microsecondsSinceEpoch) {
            break;
          }
          verified[entry.key] = file;
        }
        if (verified.length == objects.length) {
          _installed = {
            for (final e in files.entries) e.key: verified[e.value.sha]!,
          };
          onVerified(_installed);
          phase = OptionalDownloadPhase.ready;
          receivedBytes = totalBytes;
          completedFiles = objects.length;
          return;
        }
      }
    } on FileSystemException {
      /* No completed optional library yet. */
    } on FormatException {
      /* Retry preserves all existing object files. */
    } on TypeError {
      /* A damaged receipt cannot activate unverified files. */
    }
    try {
      final queue = jsonDecode(await _queue.readAsString()) as Map;
      requested = queue['requested'] == true;
      if (requested) phase = OptionalDownloadPhase.paused;
    } on FileSystemException {
      /* Fresh install. */
    } on FormatException {
      /* No automatic network on malformed state. */
    } on TypeError {
      /* No automatic network on malformed state. */
    }
  }

  Future<void> _write(File file, Object value) async {
    final temp = File('${file.path}.next');
    await temp.writeAsString(jsonEncode(value), flush: true);
    await temp.rename(file.path);
  }

  Future<void> start() =>
      _pending ??= _run().whenComplete(() => _pending = null);

  void pause() {
    if (phase != OptionalDownloadPhase.downloading) return;
    _pauseRequested = true;
    _active?.close();
  }

  void _progress(int bytes, {bool force = false}) {
    receivedBytes = bytes;
    final now = DateTime.now();
    if (force || now.difference(_lastNotification).inMilliseconds >= 120) {
      _lastNotification = now;
      notifyListeners();
    }
  }

  Future<void> _run() async {
    if (ready) return;
    requested = true;
    _pauseRequested = false;
    error = null;
    receivedBytes = 0;
    completedFiles = 0;
    phase = OptionalDownloadPhase.downloading;
    notifyListeners();
    final transfer = _transport();
    _active = transfer;
    final before = _installed;
    var completedBytes = 0;
    try {
      await _write(_queue, {'requested': true, 'index': indexHash});
      for (final entry in objects.entries) {
        if (_pauseRequested) break;
        await transfer.fetch(
          url: baseUrl.resolve(entry.key),
          destination: objectFile(entry.key),
          bytes: entry.value.bytes,
          digest: entry.key,
          onProgress: (n, _) => _progress(completedBytes + n),
        );
        completedBytes += entry.value.bytes;
        completedFiles++;
        _progress(completedBytes, force: true);
      }
      if (_pauseRequested) {
        phase = OptionalDownloadPhase.paused;
        return;
      }
      phase = OptionalDownloadPhase.installing;
      notifyListeners();
      _installed = {
        for (final e in files.entries) e.key: objectFile(e.value.sha),
      };
      onVerified(_installed);
      await onActivate?.call();
      final stamps = <String, int>{};
      for (final sha in objects.keys) {
        stamps[sha] = (await objectFile(
          sha,
        ).stat()).modified.microsecondsSinceEpoch;
      }
      await _write(_receipt, {'index': indexHash, 'objects': stamps});
      await _write(_queue, {'requested': false, 'index': indexHash});
      phase = OptionalDownloadPhase.ready;
      receivedBytes = totalBytes;
    } catch (e) {
      _installed = before;
      onVerified(_installed);
      phase = _pauseRequested
          ? OptionalDownloadPhase.paused
          : OptionalDownloadPhase.failed;
      if (!_pauseRequested) error = e.toString();
    } finally {
      transfer.close();
      _active = null;
      notifyListeners();
    }
  }
}
