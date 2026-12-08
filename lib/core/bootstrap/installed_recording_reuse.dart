import 'dart:convert';
import 'dart:io';
import 'dart:ffi';
import 'package:ffi/ffi.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reuse active, app-managed recordings during migration to publisher delivery.
/// The saved package selection and sizes locate candidates. Only the signed digest authorizes use.
class InstalledRecordingReuse {
  InstalledRecordingReuse(this.root);
  final Directory root;
  Future<Map<int, List<File>>>? _index;
  static final _folderName = RegExp(r'^bundled-[a-z0-9-]+-[0-9a-f]{64}$');
  static final _audioName = RegExp(
    r'^[^/\\]+\.(mp3|wav)$',
    caseSensitive: false,
  );

  Future<Map<int, List<File>>> _candidates() async {
    final sizes = <int, List<File>>{};
    final pointer = File('${root.path}/bundled-current.json');
    final Map folders;
    try {
      final value = jsonDecode(await pointer.readAsString());
      if (value is! Map) return sizes;
      folders = value;
    } on FileSystemException {
      return sizes;
    } on FormatException {
      return sizes;
    }
    for (final name in folders.values.whereType<String>().toSet()) {
      if (!_folderName.hasMatch(name)) continue;
      final directory = Directory('${root.path}/$name');
      try {
        if (await FileSystemEntity.type(directory.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        // Older releases have partial or missing receipts. Index each selected
        // package directory once, including its small manifest as a candidate.
        await for (final item in directory.list(followLinks: false)) {
          if (item is! File) continue;
          final basename = item.uri.pathSegments.last;
          if (basename != 'audio-manifest.json' &&
              !_audioName.hasMatch(basename)) {
            continue;
          }
          final size = await item.length();
          (sizes[size] ??= []).add(item);
        }
      } on FileSystemException {
        // A package removed during an upgrade can be fetched normally.
      }
    }
    return sizes;
  }

  Future<bool> restore(String digest, int bytes, File target) async {
    final current = await target.stat();
    if (current.type == FileSystemEntityType.file &&
        current.size == bytes &&
        (await sha256.bind(target.openRead()).first).toString() == digest) {
      return true;
    }
    final sizes = await (_index ??= _candidates());
    final candidates = sizes[bytes];
    if (candidates == null) return false;
    final temp = await target.parent.createTemp('.reuse-');
    try {
      final staged = File('${temp.path}/object');
      for (final source in candidates) {
        try {
          await linkOrCopyRecording(source, staged);
          if (await staged.length() == bytes &&
              (await sha256.bind(staged.openRead()).first).toString() ==
                  digest) {
            await staged.rename(target.path);
            return true;
          }
        } on FileSystemException {
          // Missing or inaccessible candidates fall through to the downloader.
        } finally {
          if (await staged.exists()) await staged.delete();
        }
      }
      return false;
    } finally {
      await temp.delete(recursive: true);
    }
  }
}

/// The native helper only accepts the two private publisher/audio directories.
/// On filesystems that cannot hard-link, File.copy streams a verified copy.
Future<void> linkOrCopyRecording(
  File source,
  File target, {
  bool immutableReference = false,
}) async {
  // The curated cache remains the owner of these verified recording bytes.
  // A reference works even on Android filesystems that disallow hard links.
  if (immutableReference && Platform.isAndroid) {
    try {
      await Link(target.path).create(source.path);
      return;
    } on FileSystemException {
      // Fall back to the existing guarded link or streaming copy.
    }
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      final linked = await const MethodChannel('studybible/publisher_assets')
          .invokeMethod<bool>('linkInstalledRecording', {
            'source': source.path,
            'destination': target.path,
          });
      if (linked == true) return;
    } on MissingPluginException {
      // Older native hosts use the copy path.
    } on PlatformException {
      // Includes filesystems without hard links.
    }
  }
  if (Platform.isMacOS || Platform.isIOS) {
    final from = source.path.toNativeUtf8(), to = target.path.toNativeUtf8();
    try {
      final link = DynamicLibrary.process()
          .lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
            int Function(Pointer<Utf8>, Pointer<Utf8>)
          >('link');
      if (link(from, to) == 0) return;
    } on ArgumentError {
      /* Older hosts can stream a copy instead. */
    } finally {
      malloc.free(from);
      malloc.free(to);
    }
  }
  await source.copy(target.path);
}
