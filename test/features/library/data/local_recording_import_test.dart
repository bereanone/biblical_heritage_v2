import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/bundled_audio_installer.dart';
import 'package:studybible2/features/library/data/verified_audio_download.dart';

void main() {
  late Directory dir;
  late Directory root;
  late VerifiedAudioDownload download;
  const hash =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const title = 'Patriarchs and Prophets — Listening Review';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('local_book_recording_');
    root = Directory('${dir.path}/audio');
    await root.create();
    download = VerifiedAudioDownload();
    await File(
      '${root.path}/bundled-current.json',
    ).writeAsString(jsonEncode({'existing-book': 'existing-folder'}));
  });
  tearDown(() async {
    download.close();
    await dir.delete(recursive: true);
  });
  Future<File> archive({
    bool corrupt = false,
    bool extra = false,
    bool missing = false,
    bool duplicate = false,
  }) async {
    final audio = [1, 2, 3, 4];
    final manifest = utf8.encode(
      jsonEncode({
        'title': title,
        'requires_source_sha256': hash,
        'total_chapters': duplicate ? 2 : 1,
        'tracks': [
          {
            'chapter': 1,
            'file': 'chapter.mp3',
            'bytes': audio.length,
            'sha256': sha256.convert(audio).toString(),
            'cues': [],
          },
          if (duplicate)
            {
              'chapter': 2,
              'file': 'chapter.mp3',
              'bytes': audio.length,
              'sha256': sha256.convert(audio).toString(),
              'cues': [],
            },
        ],
      }),
    );
    final zip = Archive()
      ..addFile(ArchiveFile('audio-manifest.json', manifest.length, manifest));
    if (!missing)
      zip.addFile(
        ArchiveFile(
          'chapter.mp3',
          audio.length,
          corrupt ? [4, 3, 2, 1] : audio,
        ),
      );
    if (extra) zip.addFile(ArchiveFile('../outside.mp3', 1, [8]));
    final source = File('${dir.path}/recording.zip');
    await source.writeAsBytes(ZipEncoder().encode(zip));
    return source;
  }

  test(
    'local recording is source-bound, selected atomically and leaves source ZIP intact',
    () async {
      final source = await archive();
      final before = await source.readAsBytes();
      final stamp = await source.lastModified();
      final installer = BundledAudioInstaller(root, download);
      final result = await installer.installLocal(
        archiveFile: source,
        sourceHash: hash,
        title: title,
      );
      expect(await File('${result.path}/chapter.mp3').readAsBytes(), [
        1,
        2,
        3,
        4,
      ]);
      final selected =
          jsonDecode(
                await File('${root.path}/bundled-current.json').readAsString(),
              )
              as Map;
      expect(selected['existing-book'], 'existing-folder');
      expect(
        selected.values,
        contains(result.uri.pathSegments.where((s) => s.isNotEmpty).last),
      );
      expect(await source.readAsBytes(), before);
      expect(await source.lastModified(), stamp);
      expect(
        (await installer.installLocal(
          archiveFile: source,
          sourceHash: hash,
          title: title,
        )).path,
        result.path,
      );
    },
  );
  test(
    'a different source or title cannot replace a selected recording',
    () async {
      final source = await archive();
      final installer = BundledAudioInstaller(root, download);
      for (final args in [
        (hash.replaceAll('a', 'b'), title),
        (hash, 'Another book'),
      ]) {
        await expectLater(
          installer.installLocal(
            archiveFile: source,
            sourceHash: args.$1,
            title: args.$2,
          ),
          throwsFormatException,
        );
        expect(
          jsonDecode(
            await File('${root.path}/bundled-current.json').readAsString(),
          ),
          {'existing-book': 'existing-folder'},
        );
      }
    },
  );
  for (final kind in ['corrupt', 'extra', 'missing', 'duplicate']) {
    test(
      '$kind local package does not become playable or alter prior selection',
      () async {
        final source = await archive(
          corrupt: kind == 'corrupt',
          extra: kind == 'extra',
          missing: kind == 'missing',
          duplicate: kind == 'duplicate',
        );
        final before = await source.readAsBytes();
        await expectLater(
          BundledAudioInstaller(
            root,
            download,
          ).installLocal(archiveFile: source, sourceHash: hash, title: title),
          throwsFormatException,
        );
        expect(
          jsonDecode(
            await File('${root.path}/bundled-current.json').readAsString(),
          ),
          {'existing-book': 'existing-folder'},
        );
        expect(await source.readAsBytes(), before);
        expect(await File('${dir.path}/outside.mp3').exists(), false);
      },
    );
  }
}
