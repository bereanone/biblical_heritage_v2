import 'library_reader_cover_profile.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'verified_audio_download.dart';
import '../../../core/bootstrap/installed_recording_reuse.dart';
import '../../../core/bootstrap/publisher_content.dart';

/// Installs an immutable audio package. The playable manifest is published last.
class BundledAudioInstaller {
  BundledAudioInstaller(this.root, this.download);
  final Directory root;
  final VerifiedAudioDownload download;

  static final localImportRevision = ValueNotifier<int>(0);

  /// A user-picked local recording belongs only to the exact open book.
  /// The ZIP is streamed, verified, and retained as a read-only source.
  Future<Directory> installLocal({
    required File archiveFile,
    required String sourceHash,
    required String title,
  }) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(sourceHash)) {
      throw const FormatException('This book has no verified source identity.');
    }
    final rootPath = root.path;
    final archivePath = archiveFile.path;
    final inspected = await Isolate.run(() async {
      final input = InputFileStream(archivePath);
      try {
        final archive = ZipDecoder().decodeStream(input);
        final manifests = archive.files
            .where((f) => f.name == 'audio-manifest.json')
            .toList();
        if (archive.files.length > 5000 ||
            manifests.length != 1 ||
            !manifests.single.isFile ||
            manifests.single.size > 80 * 1024 * 1024 ||
            manifests.single.isSymbolicLink) {
          throw const FormatException(
            'Choose a complete book recording package.',
          );
        }
        final bytes = manifests.single.content as List<int>;
        final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        if (data['requires_source_sha256'] != sourceHash ||
            data['title'] != title) {
          throw const FormatException(
            'This recording belongs to a different book edition.',
          );
        }
        final tracks = (data['tracks'] as List).cast<Map>();
        if (tracks.isEmpty ||
            tracks.length != data['total_chapters'] ||
            List.generate(
              tracks.length,
              (i) => tracks[i]['chapter'] != i + 1,
            ).any((v) => v)) {
          throw const FormatException(
            'The recording package has incomplete chapters.',
          );
        }
        final hash = sha256.convert(bytes).toString();
        return <String, dynamic>{
          'id': 'local-book-${sourceHash.substring(0, 16)}',
          'sha256': hash,
          'files': [
            {
              'name': 'audio-manifest.json',
              'bytes': bytes.length,
              'sha256': hash,
            },
            for (final track in tracks)
              {
                'name': track['file'],
                'bytes': track['bytes'],
                'sha256': track['sha256'],
              },
          ],
        };
      } finally {
        await input.close();
      }
    });
    final (destination, files) = _package(inspected);
    if (!await _complete(destination, files)) {
      await Isolate.run(
        () => _unpack(
          rootPath,
          archivePath,
          destination.path,
          inspected['id'] as String,
          inspected['sha256'] as String,
          files,
          deleteCache: false,
        ),
      );
    }
    await _writeReceipt(destination, files);
    await _select(inspected['id'] as String, destination);
    localImportRevision.value++;
    return destination;
  }

  Future<Directory> install(
    Map<String, dynamic> spec, {
    void Function(int, int)? onProgress,
  }) async {
    final id = spec['id'] as String;
    final hash = spec['sha256'] as String;
    final (destination, files) = _package(spec);
    if (await _receiptMatches(destination, files) ||
        await _complete(destination, files)) {
      await _writeReceipt(destination, files);
      await _select(id, destination);
      return destination;
    }
    final cache = File(p.join(root.path, '.downloads', '$hash.zip'));
    await download.fetch(
      url: Uri.parse(spec['url'] as String),
      destination: cache,
      bytes: spec['bytes'] as int,
      digest: hash,
      onProgress: onProgress,
    );
    final rootPath = root.path;
    final cachePath = cache.path;
    final destinationPath = destination.path;
    await Isolate.run(
      () => _unpack(rootPath, cachePath, destinationPath, id, hash, files),
    );
    await _writeReceipt(destination, files);
    await _select(id, destination);
    return destination;
  }

  /// Install packaged recordings one track at a time to bound mobile memory.
  /// The package becomes playable only after every member passes validation.
  Future<Directory> installAssets(
    Map<String, dynamic> spec,
    AssetBundle assets, {
    void Function(int, int)? onProgress,
  }) async {
    final id = spec['id'] as String;
    final hash = spec['sha256'] as String;
    final (destination, files) = _package(spec);
    if (await _receiptMatches(destination, files) ||
        await _complete(destination, files)) {
      await _writeReceipt(destination, files);
      await _select(id, destination);
      return destination;
    }
    final staging = Directory(p.join(root.path, '.installing-$id-$hash'));
    await staging.create(recursive: true);
    final total = files.values.fold<int>(
      0,
      (n, file) => n + (file['bytes'] as int),
    );
    var received = 0;
    for (final entry in files.entries) {
      await _stageVerifiedAsset(assets, staging, entry.key, entry.value);
      // _complete streams and validates every staged member before activation.
      received += entry.value['bytes'] as int;
      onProgress?.call(received, total);
    }
    if (!await _complete(staging, files)) {
      throw const FormatException('Bundled recording package is incomplete');
    }
    final manifest =
        jsonDecode(
              await File(
                p.join(staging.path, 'audio-manifest.json'),
              ).readAsString(),
            )
            as Map;
    final tracks = manifest['tracks'] as List;
    if (tracks.isEmpty || tracks.any((t) => !files.containsKey(t['file']))) {
      throw const FormatException('Audio manifest references missing tracks');
    }
    if (await destination.exists()) await destination.delete(recursive: true);
    await staging.rename(destination.path);
    await _writeReceipt(destination, files);
    await _select(id, destination);
    return destination;
  }

  (Directory, Map<String, Map<String, dynamic>>) _package(
    Map<String, dynamic> spec,
  ) {
    final id = spec['id'] as String;
    final hash = spec['sha256'] as String;
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(id) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('Invalid audio package identity');
    }
    final allowStepsWav =
        spec['delivery'] == 'assets' &&
        spec['requires_source_sha256'] == stepsToChristClearedSourceHash;
    final files = <String, Map<String, dynamic>>{};
    for (final raw in spec['files'] as List) {
      final file = Map<String, dynamic>.from(raw as Map);
      final name = file['name'] as String;
      if (p.basename(name) != name ||
          name.contains('..') ||
          name.contains('\\') ||
          !(name.endsWith('.mp3') ||
              (allowStepsWav && name.endsWith('.wav')) ||
              name == 'audio-manifest.json') ||
          files.containsKey(name) ||
          (file['bytes'] as int) <= 0 ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(file['sha256'] as String)) {
        throw const FormatException('Invalid audio package member');
      }
      files[name] = file;
    }
    if (!files.containsKey('audio-manifest.json')) {
      throw const FormatException('Audio package has no manifest');
    }
    final destination = Directory(p.join(root.path, 'bundled-$id-$hash'));
    return (destination, files);
  }

  /// Fast local check of files previously verified against the pinned hashes.
  Future<bool> isReady(Map<String, dynamic> spec) async {
    final (destination, files) = _package(spec);
    if (!await _receiptMatches(destination, files)) return false;
    try {
      final pointer =
          jsonDecode(
                await File(
                  p.join(root.path, 'bundled-current.json'),
                ).readAsString(),
              )
              as Map;
      return pointer[spec['id']] == p.basename(destination.path);
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
  }

  /// Silently adopt an existing complete package. Expensive hashing runs off
  /// the UI isolate; no receipt or selection is published until it succeeds.
  /// An interrupted check simply restarts without changing the recordings.
  Future<bool> verifyInstalled(Map<String, dynamic> spec) async {
    if (await isReady(spec)) return true;
    final (destination, files) = _package(spec);
    if (await _fileStats(destination, files) == null) return false;
    final path = destination.path;
    final valid = await Isolate.run(() => _complete(Directory(path), files));
    if (!valid) return false;
    await _writeReceipt(destination, files);
    await _select(spec['id'] as String, destination);
    return true;
  }

  static String _fileSetDigest(Map<String, Map<String, dynamic>> files) =>
      sha256.convert(utf8.encode(jsonEncode(files))).toString();

  static Future<Map<String, dynamic>?> _fileStats(
    Directory directory,
    Map<String, Map<String, dynamic>> files,
  ) async {
    final result = <String, dynamic>{};
    for (final entry in files.entries) {
      final stat = await File(p.join(directory.path, entry.key)).stat();
      if (stat.type != FileSystemEntityType.file ||
          stat.size != entry.value['bytes']) {
        return null;
      }
      result[entry.key] = [
        stat.size,
        stat.modified.microsecondsSinceEpoch,
        stat.changed.microsecondsSinceEpoch,
      ];
    }
    return result;
  }

  static Future<bool> _receiptMatches(
    Directory directory,
    Map<String, Map<String, dynamic>> files,
  ) async {
    try {
      final receipt =
          jsonDecode(
                await File(
                  p.join(directory.path, '.verified.json'),
                ).readAsString(),
              )
              as Map;
      if (receipt['schema'] != 1 ||
          receipt['fileSet'] != _fileSetDigest(files)) {
        return false;
      }
      final stats = await _fileStats(directory, files);
      return stats != null && jsonEncode(stats) == jsonEncode(receipt['stats']);
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
  }

  static Future<void> _writeReceipt(
    Directory directory,
    Map<String, Map<String, dynamic>> files,
  ) async {
    final stats = await _fileStats(directory, files);
    if (stats == null) {
      throw const FormatException(
        'Verified audio files changed during installation',
      );
    }
    final receipt = File(p.join(directory.path, '.verified.json'));
    final temporary = File('${receipt.path}.new');
    await temporary.writeAsString(
      jsonEncode({
        'schema': 1,
        'fileSet': _fileSetDigest(files),
        'stats': stats,
      }),
      flush: true,
    );
    await temporary.rename(receipt.path);
  }

  static Future<void> _unpack(
    String rootPath,
    String cachePath,
    String destinationPath,
    String id,
    String hash,
    Map<String, Map<String, dynamic>> files, {
    bool deleteCache = true,
  }) async {
    final cache = File(cachePath);
    final destination = Directory(destinationPath);
    final staging = Directory(p.join(rootPath, '.installing-$id-$hash'));
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    final input = InputFileStream(cache.path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final seen = <String>{};
      for (final member in archive.files) {
        final expected = files[member.name];
        if (!member.isFile ||
            member.isSymbolicLink ||
            expected == null ||
            !seen.add(member.name) ||
            member.size != expected['bytes']) {
          throw const FormatException('Unexpected audio archive member');
        }
        final output = OutputFileStream(p.join(staging.path, member.name));
        try {
          member.writeContent(output);
        } finally {
          await output.close();
        }
      }
      if (seen.length != files.length || !await _complete(staging, files)) {
        throw const FormatException('Audio package is incomplete or damaged');
      }
      // A manifest with bad track references must never become playable.
      final manifest =
          jsonDecode(
                await File(
                  p.join(staging.path, 'audio-manifest.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final tracks = manifest['tracks'] as List;
      if (tracks.isEmpty || tracks.any((t) => !files.containsKey(t['file']))) {
        throw const FormatException('Audio manifest references missing tracks');
      }
      if (await destination.exists()) {
        // Only an invalid directory of this exact content hash is replaced.
        await destination.delete(recursive: true);
      }
      await staging.rename(destination.path);
      if (deleteCache) await cache.delete();
    } finally {
      await input.close();
    }
  }

  Future<void> _select(String id, Directory directory) async {
    final pointer = File(p.join(root.path, 'bundled-current.json'));
    final current = await pointer.exists()
        ? Map<String, dynamic>.from(
            jsonDecode(await pointer.readAsString()) as Map,
          )
        : <String, dynamic>{};
    current[id] = p.basename(directory.path);
    final temporary = File('${pointer.path}.installing');
    await temporary.writeAsString(jsonEncode(current), flush: true);
    await temporary.rename(pointer.path);
  }

  static Future<bool> _complete(
    Directory directory,
    Map<String, Map<String, dynamic>> files,
  ) async {
    for (final entry in files.entries) {
      final file = File(p.join(directory.path, entry.key));
      if (!await file.exists() ||
          await file.length() != entry.value['bytes'] ||
          (await sha256.bind(file.openRead()).first).toString() !=
              entry.value['sha256']) {
        return false;
      }
    }
    return true;
  }
}

Future<void> _stageVerifiedAsset(
  AssetBundle assets,
  Directory staging,
  String name,
  Map<String, dynamic> spec,
) async {
  final asset = spec['asset'];
  if (asset is! String ||
      !RegExp(r'^assets/bundled_library/files/[a-f0-9]{64}$').hasMatch(asset)) {
    throw const FormatException('Invalid bundled recording asset');
  }
  final output = File(p.join(staging.path, name));
  // Unlink an earlier staged recording before retrying.
  if (await FileSystemEntity.type(output.path, followLinks: false) !=
      FileSystemEntityType.notFound)
    await output.delete();
  final publisher = assets is PublisherContent ? assets : null;
  final stored = publisher?.installedFile(asset);
  if (stored != null) {
    await linkOrCopyRecording(
      stored,
      output,
      immutableReference: publisher!.curatedTopShelf,
    );
  } else {
    final data = await assets.load(asset);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (bytes.length != spec['bytes'] ||
        sha256.convert(bytes).toString() != spec['sha256']) {
      throw const FormatException('Bundled recording failed integrity check');
    }
    await output.writeAsBytes(bytes, flush: true);
    assets.evict(asset);
  }
}
