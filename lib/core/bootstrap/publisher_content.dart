import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/library/data/verified_audio_download.dart';
import 'installed_recording_reuse.dart';
import 'optional_publisher_download.dart';

class OfflineLibrarySetup implements Exception {
  const OfflineLibrarySetup(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The signed app pins each publisher file. User documents live elsewhere.
class PublisherContent extends CachingAssetBundle {
  PublisherContent(this.bundled);
  static final instance = PublisherContent(rootBundle);
  static const indexKey = 'assets/publisher_delivery.json';
  final AssetBundle bundled;
  Map<String, File> _installed = {};
  OptionalPublisherDownload? optionalDownload;

  /// A core build ships the Bible, its audio and study resources only. Books
  /// arrive through the optional Get actions, never from embedded media.
  bool coreOnly = false;
  bool get optionalMode => optionalDownload != null || coreOnly;
  bool get optionalReady => optionalDownload?.ready == true;
  bool get curatedTopShelf => coreOnly && optionalDownload != null;

  File? installedFile(String key) => _installed[key];

  @override
  Future<ByteData> load(String key) async {
    final file = _installed[key];
    if (file == null) return bundled.load(key);
    return ByteData.sublistView(await file.readAsBytes());
  }

  Future<void> prepare(void Function(String) status) async {
    final config = jsonDecode(await bundled.loadString(indexKey)) as Map;
    if (config['schema'] != 1) {
      throw const FormatException('Unknown publisher content index');
    }
    if (config['mode'] == 'bundled') return;
    if (config['mode'] == 'core') {
      coreOnly = true;
      return;
    }
    if (config['mode'] == 'optional') {
      coreOnly = config['curated_top_shelf'] == true;
      final support = await getApplicationSupportDirectory();
      final storeName = coreOnly
          ? 'PublisherTopShelf-v1'
          : 'PublisherContent-v1';
      var store = Directory('${support.path}/$storeName');
      if (Platform.isIOS) {
        final paths = await const MethodChannel(
          'studybible/publisher_content',
        ).invokeMapMethod<String, String>('paths');
        if (paths == null) throw StateError('Library storage is unavailable');
        final sharedStore = paths['store']!;
        store = Directory(coreOnly ? '$sharedStore/TopShelf-v1' : sharedStore);
      }
      final queue = OptionalPublisherDownload(
        config: config,
        directory: store,
        onVerified: (files) {
          _installed = files;
          clear();
        },
      );
      await queue.prepare();
      optionalDownload = queue;
      return;
    }
    if (Platform.isIOS) {
      final paths = await const MethodChannel(
        'studybible/publisher_content',
      ).invokeMapMethod<String, String>('paths');
      if (paths == null) {
        throw StateError('Offline library storage is unavailable');
      }
      await sync(
        config,
        Directory(paths['store']!),
        status,
        embedded: Directory(paths['assets']!),
      );
    } else {
      final support = await getApplicationSupportDirectory();
      await sync(
        config,
        Directory('${support.path}/PublisherContent-v1'),
        status,
        recordings:
            Platform.isAndroid &&
                (config['mode'] == 'split' || config['mode'] == 'archive')
            ? Directory(
                '${(await getApplicationDocumentsDirectory()).path}/elibrary_audio',
              )
            : null,
      );
    }
  }

  Future<void> sync(
    Map config,
    Directory store,
    void Function(String) status, {
    Directory? embedded,
    Directory? recordings,
  }) async {
    final mode = config['mode'];
    if (mode != 'bridge' && mode != 'split' && mode != 'archive') {
      throw const FormatException('Invalid publisher delivery mode');
    }
    final entries = config['files'] as Map;
    final base = mode == 'split' ? Uri.parse(config['base'] as String) : null;
    final missing = <String, int>{};
    final resolved = <String, File>{};
    final shaPattern = RegExp(r'^[a-f0-9]{64}$');
    final receipt = File('${store.path}/installed.json');
    await store.create(recursive: true);
    Map previous = {};
    if (await receipt.exists()) {
      try {
        final parsed = jsonDecode(await receipt.readAsString());
        if (parsed is Map) previous = parsed;
      } on FormatException {
        /* Interrupted or older receipt: verify existing files. */
      }
    }
    final checked = <String, int>{};
    final transfer = VerifiedAudioDownload();
    final reuse = recordings == null
        ? null
        : InstalledRecordingReuse(recordings);
    try {
      var completed = 0;
      for (final entry in entries.entries) {
        final key = entry.key as String;
        final row = entry.value as List;
        final sha = row[0] as String;
        final size = row[1] as int;
        if (!key.startsWith('assets/') ||
            key.contains('..') ||
            key.contains('\\') ||
            !shaPattern.hasMatch(sha) ||
            size <= 0) {
          throw const FormatException('Invalid publisher file');
        }
        final name = key.endsWith('.m4a') ? '$sha.m4a' : sha;
        final file = File('${store.path}/$name');
        var stat = await file.stat();
        final knownStamp = checked[name] ?? previous[name];
        if (stat.type != FileSystemEntityType.file ||
            stat.size != size ||
            stat.modified.microsecondsSinceEpoch != knownStamp) {
          if (completed % 20 == 0 || completed == 0) {
            status(
              'Preparing offline library (${completed + 1} of ${entries.length})…',
            );
          }
          if (mode == 'bridge') {
            if (stat.size != size ||
                (await sha256.bind(file.openRead()).first).toString() != sha) {
              final tmp = await store.createTemp('.seed-');
              try {
                final copy = File('${tmp.path}/content');
                final source = embedded == null
                    ? null
                    : File('${embedded.path}/$key');
                if (source != null && await source.exists()) {
                  await source.copy(copy.path);
                } else {
                  final data = await bundled.load(key);
                  await copy.writeAsBytes(
                    data.buffer.asUint8List(
                      data.offsetInBytes,
                      data.lengthInBytes,
                    ),
                    flush: true,
                  );
                }
                if (await copy.length() != size ||
                    (await sha256.bind(copy.openRead()).first).toString() !=
                        sha) {
                  throw const FormatException(
                    'Publisher media failed verification',
                  );
                }
                await copy.rename(file.path);
              } finally {
                await tmp.delete(recursive: true);
              }
            }
          } else if (mode == 'archive' &&
              stat.type == FileSystemEntityType.file &&
              stat.size == size &&
              (await sha256.bind(file.openRead()).first).toString() == sha) {
            // A previous import verified this object before the full shelf could be activated.
          } else if (!(reuse != null &&
              key == 'assets/bundled_library/files/$sha' &&
              await reuse.restore(sha, size, file))) {
            if (mode == 'archive') {
              missing[name] = size;
              resolved[key] = file;
              completed++;
              continue;
            }
            await transfer.fetch(
              url: base!.resolve(sha),
              destination: file,
              bytes: size,
              digest: sha,
            );
          }
          stat = await file.stat();
        }
        checked[name] = stat.modified.microsecondsSinceEpoch;
        resolved[key] = file;
        completed++;
      }
      if (missing.isNotEmpty) {
        const picker = MethodChannel('studybible/offline_library');
        status(
          'Choose the Biblical Heritage offline library ZIP from Downloads.',
        );
        picker.setMethodCallHandler((call) async {
          if (call.method == 'progress') {
            final counts = call.arguments as List;
            status(
              'Installing offline library (${counts[0]} of ${counts[1]})…',
            );
          }
        });
        try {
          final ok = await picker.invokeMethod<bool>('importPack', {
            'objects': missing,
          });
          if (ok != true) {
            throw const OfflineLibrarySetup(
              'Choose the offline library ZIP that came with the Android installer.',
            );
          }
        } on PlatformException catch (e) {
          throw OfflineLibrarySetup(
            e.message ?? 'The offline library ZIP could not be read.',
          );
        } finally {
          picker.setMethodCallHandler(null);
        }
        for (final object in missing.entries) {
          final stat = await File('${store.path}/${object.key}').stat();
          if (stat.type != FileSystemEntityType.file ||
              stat.size != object.value) {
            throw const OfflineLibrarySetup(
              'The ZIP did not provide the complete offline library.',
            );
          }
          checked[object.key] = stat.modified.microsecondsSinceEpoch;
        }
      }
      // Activate only after every changed object is available. A failed transfer
      // keeps the previous set and all its files available for an offline retry.
      if (checked.length != previous.length ||
          checked.entries.any((e) => previous[e.key] != e.value)) {
        final temp = File('${receipt.path}.new');
        await temp.writeAsString(jsonEncode(checked), flush: true);
        await temp.rename(receipt.path);
      }
      _installed = resolved;
      for (final name in previous.keys.whereType<String>()) {
        if (!checked.containsKey(name) &&
            RegExp(r'^[a-f0-9]{64}(\.m4a)?$').hasMatch(name)) {
          final obsolete = File('${store.path}/$name');
          try {
            await obsolete.delete();
          } on FileSystemException {
            /* Best-effort cleanup. */
          }
        }
      }
    } finally {
      transfer.close();
    }
  }
}
