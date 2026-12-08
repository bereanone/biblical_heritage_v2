import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/bootstrap/publisher_content.dart';

class _Bundle extends CachingAssetBundle {
  final files = <String, List<int>>{};
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(files[key]!));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'offline ZIP setup resumes with only missing or damaged objects',
    () async {
      final dir = await Directory.systemTemp.createTemp('publisher-archive-');
      addTearDown(() => dir.delete(recursive: true));
      const channel = MethodChannel('studybible/offline_library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final source = _Bundle();
      final content = PublisherContent(source);
      const existing = 'assets/existing';
      final oldBytes = utf8.encode('existing book');
      final oldHash = sha256.convert(oldBytes).toString();
      source.files[existing] = oldBytes;
      final previous = {
        'mode': 'bridge',
        'files': {
          existing: [oldHash, oldBytes.length],
        },
      };
      await content.sync(previous, dir, (_) {});
      final earlierReceipt = await File(
        '${dir.path}/installed.json',
      ).readAsString();
      final audio = utf8.encode('chapter audio');
      final book = utf8.encode('edition');
      final audioName = '${sha256.convert(audio)}.m4a';
      final bookHash = sha256.convert(book).toString();
      final config = {
        'mode': 'archive',
        'files': {
          existing: [oldHash, oldBytes.length],
          'assets/audio/chapter.m4a': [
            sha256.convert(audio).toString(),
            audio.length,
          ],
          'assets/book': [bookHash, book.length],
        },
      };
      final selections = <Map>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'importPack');
        selections.add((call.arguments as Map)['objects'] as Map);
        if (selections.length == 1) return false;
        if (selections.length == 2) {
          // The native importer atomically saves each verified entry as it progresses.
          await File('${dir.path}/$audioName').writeAsBytes(audio);
          await File(
            '${dir.path}/$bookHash',
          ).writeAsBytes(List.filled(book.length, 99));
          throw PlatformException(
            code: 'import_library',
            message: 'Interrupted',
          );
        }
        await File('${dir.path}/$bookHash').writeAsBytes(book);
        return true;
      });

      await expectLater(
        content.sync(config, dir, (_) {}),
        throwsA(isA<OfflineLibrarySetup>()),
      );
      await expectLater(
        content.sync(config, dir, (_) {}),
        throwsA(isA<OfflineLibrarySetup>()),
      );
      expect(
        await File('${dir.path}/installed.json').readAsString(),
        earlierReceipt,
      );
      expect(await content.installedFile(existing)!.readAsBytes(), oldBytes);
      expect(content.installedFile('assets/book'), isNull);
      await content.sync(config, dir, (_) {});
      expect(selections, [
        {audioName: audio.length, bookHash: book.length},
        {audioName: audio.length, bookHash: book.length},
        {bookHash: book.length},
      ]);
      expect(await content.installedFile('assets/book')!.readAsBytes(), book);
      expect(
        await content.installedFile('assets/audio/chapter.m4a')!.readAsBytes(),
        audio,
      );
      final reopened = PublisherContent(_Bundle());
      await reopened.sync(config, dir, (_) {});
      expect(selections.length, 3);
      expect(await reopened.installedFile(existing)!.readAsBytes(), oldBytes);
    },
  );

  test(
    'a clean archive installation refuses an incomplete picker result',
    () async {
      final store = await Directory.systemTemp.createTemp(
        'publisher-archive-new-',
      );
      addTearDown(() => store.delete(recursive: true));
      const channel = MethodChannel('studybible/offline_library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bytes = utf8.encode('edition');
      final sha = sha256.convert(bytes).toString();
      final config = {
        'mode': 'archive',
        'files': {
          'assets/edition': [sha, bytes.length],
        },
      };
      final content = PublisherContent(_Bundle());
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      await expectLater(
        content.sync(config, store, (_) {}),
        throwsA(isA<OfflineLibrarySetup>()),
      );
      expect(content.installedFile('assets/edition'), isNull);
      expect(await File('${store.path}/installed.json').exists(), isFalse);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect((call.arguments as Map)['objects'], {sha: bytes.length});
        await File('${store.path}/$sha').writeAsBytes(bytes);
        return true;
      });
      await content.sync(config, store, (_) {});
      expect(
        await content.installedFile('assets/edition')!.readAsBytes(),
        bytes,
      );
    },
  );

}
