import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/bootstrap/publisher_content.dart';

class _Bundle extends CachingAssetBundle {
  final files = <String, List<int>>{};
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(files[key]!));
}

void main() {
  test(
    'an Android tester upgrade reuses exact selected recordings and fetches only a changed track',
    () async {
      // Exercise the streaming-copy fallback as a legacy native host would.
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final root = await Directory.systemTemp.createTemp('publisher-reuse-');
      addTearDown(() => root.delete(recursive: true));
      final recordings = Directory('${root.path}/elibrary_audio');
      final store = Directory('${root.path}/PublisherContent-v1');
      final audioFolder = 'bundled-fp-${'1' * 64}';
      final active = await Directory(
        '${recordings.path}/$audioFolder',
      ).create(recursive: true);
      await File('${recordings.path}/bundled-current.json').writeAsString(
        jsonEncode({'fp': audioFolder, 'unused': '../../outside'}),
      );
      final same = utf8.encode('keep the existing audio bytes');
      final changed = utf8.encode('a different signed recording');
      final sameHash = sha256.convert(same).toString();
      final changeHash = sha256.convert(changed).toString();
      await File('${active.path}/first.mp3').writeAsBytes(same);
      await File(
        '${active.path}/wrong.mp3',
      ).writeAsBytes(List.filled(changed.length, 65));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.pathSegments.last);
        request.response.add(changed);
        await request.response.close();
      });
      const prefix = 'assets/bundled_library/files/';
      final config = {
        'schema': 1,
        'mode': 'split',
        'base': 'http://127.0.0.1:${server.port}/',
        'files': {
          '$prefix$sameHash': [sameHash, same.length],
          '$prefix$changeHash': [changeHash, changed.length],
        },
      };
      await store.create();
      await File(
        '${store.path}/$sameHash',
      ).writeAsBytes(List.filled(same.length, 88));
      final migrated = PublisherContent(_Bundle());
      await migrated.sync(config, store, (_) {}, recordings: recordings);
      expect(requests, [changeHash]);
      expect(await File('${active.path}/first.mp3').readAsBytes(), same);
      expect(
        await migrated.installedFile('$prefix$sameHash')!.readAsBytes(),
        same,
      );
      expect(
        await migrated.installedFile('$prefix$changeHash')!.readAsBytes(),
        changed,
      );
      await PublisherContent(
        _Bundle(),
      ).sync(config, store, (_) {}, recordings: recordings);
      expect(requests, [changeHash]);
    },
  );

  test(
    'an offline migration, code update and one changed track transfer only the changed bytes',
    () async {
      final dir = await Directory.systemTemp.createTemp('publisher-content-');
      addTearDown(() => dir.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final source = _Bundle();
      const track = 'assets/audio/qwen_bible/001.m4a';
      const book = 'assets/bundled_library/files/book';
      source.files.addAll({
        track: utf8.encode('chapter one'),
        book: utf8.encode('book'),
      });
      final responses = <String, List<int>>{};
      final requests = <String>[];
      server.listen((r) async {
        final sha = r.uri.pathSegments.last;
        requests.add(sha);
        r.response.add(responses[sha]!);
        await r.response.close();
      });
      Map index(String mode) => {
        'schema': 1,
        'mode': mode,
        'base': 'http://127.0.0.1:${server.port}/',
        'files': {
          for (final f in source.files.entries)
            f.key: [sha256.convert(f.value).toString(), f.value.length],
        },
      };
      final bridge = PublisherContent(source);
      await bridge.sync(index('bridge'), dir, (_) {});
      expect(requests, isEmpty);
      final next = PublisherContent(_Bundle());
      await next.sync(index('split'), dir, (_) {});
      expect(requests, isEmpty);
      expect((await next.load(book)).buffer.asUint8List(), source.files[book]);
      source.files[track] = utf8.encode('updated chapter');
      final sha = sha256.convert(source.files[track]!).toString();
      responses[sha] = List.filled(source.files[track]!.length, 0);
      await expectLater(
        next.sync(index('split'), dir, (_) {}),
        throwsFormatException,
      );
      expect(
        utf8.decode((await next.load(track)).buffer.asUint8List()),
        'chapter one',
      );
      responses[sha] = source.files[track]!;
      await next.sync(index('split'), dir, (_) {});
      expect(requests, [sha, sha]);
      expect(
        (await next.load(track)).buffer.asUint8List(),
        source.files[track],
      );
      await PublisherContent(_Bundle()).sync(index('split'), dir, (_) {});
      expect(requests, [sha, sha]);
    },
  );
}
