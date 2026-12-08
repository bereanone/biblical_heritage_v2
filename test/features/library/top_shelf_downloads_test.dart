import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/library/data/top_shelf_catalog.dart';
import 'package:studybible2/features/library/data/top_shelf_downloads.dart';

void main() {
  final reviewed = File(
    'test/fixtures/top_shelf/catalog_v2.json',
  ).readAsBytesSync();

  group('reviewed catalog', () {
    test(
      'accepts only the pinned release and lists what this app can open',
      () {
        final catalog = TopShelfCatalog.verify(reviewed);
        expect(catalog.books, hasLength(16));
        expect(catalog.audioIncluded, isFalse);
        final unavailable = catalog.books.where((b) => !b.available);
        expect(unavailable.map((b) => b.title), [
          'Fundamental Principles',
          'Daniel and the Revelation',
          'The Story of the Seer of Patmos',
        ]);
        expect(unavailable.first.unavailableReason, contains('stored-text'));
        final steps = catalog.books.firstWhere(
          (b) => b.title == 'Steps to Christ',
        );
        expect(steps.book!.path, endsWith('/${steps.book!.sha256}'));

        final altered = [...reviewed]..[reviewed.length - 2] ^= 1;
        expect(() => TopShelfCatalog.verify(altered), throwsFormatException);
      },
    );

    test('a test endpoint must be HTTPS and keeps its secret out of URLs', () {
      expect(
        TopShelfEndpoint.parse('{"base":"http://example.test/x"}'),
        isNull,
      );
      final endpoint = TopShelfEndpoint.parse(
        '{"base":"https://pilot.example/top-shelf/v2","authorization":"Bearer t"}',
      )!;
      expect(
        endpoint.resolve('catalog.json').toString(),
        'https://pilot.example/top-shelf/v2/catalog.json',
      );
      expect(endpoint.headers, {'authorization': 'Bearer t'});
      final signed = TopShelfEndpoint.parse(
        '{"signed":{"catalog.json":"https://r2.example/c?sig=1"}}',
      )!;
      expect(signed.resolve('catalog.json')!.query, 'sig=1');
      expect(signed.resolve('objects/sha256/aa/aa'), isNull);
    });
  });

  group('download queue', () {
    late Directory temp;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      temp = await Directory.systemTemp.createTemp('top_shelf_test');
      await File(
        '${temp.path}/${TopShelfEndpoint.fileName}',
      ).writeAsString(jsonEncode({'base': 'https://pilot.example/v2/'}));
    });
    tearDown(() => temp.delete(recursive: true));

    TopShelfDownloads queue({
      required List<String> log,
      bool Function()? interrupt,
      bool Function()? sameEdition,
    }) => TopShelfDownloads(
      endpointFolder: () async => temp,
      stagingFolder: () async => temp,
      read: (url, _) async {
        log.add('read ${url.path}');
        return reviewed;
      },
      fetch: (url, file, asset, headers, onProgress) async {
        log.add('fetch ${url.path}');
        onProgress(asset.bytes ~/ 2, asset.bytes);
        if (interrupt?.call() ?? false) {
          throw const SocketException('connection reset');
        }
        await file.writeAsString('epub');
        onProgress(asset.bytes, asset.bytes);
      },
      hasEdition: (itemId, digest) async => sameEdition?.call() ?? true,
      installCover: (file, itemId, digest) async {
        log.add('cover $itemId');
      },
      import: (file, book) async {
        log.add('import ${book.title}');
        return 'item-${book.title}';
      },
    );

    Future<void> waitForDownload(
      TopShelfDownloads downloads,
      String bookId,
      TopShelfStage stage,
    ) {
      final done = Completer<void>();
      void listener() {
        if (!done.isCompleted &&
            !downloads.running &&
            downloads.progress[bookId]?.stage == stage) {
          done.complete();
        }
      }

      downloads.addListener(listener);
      listener();
      return done.future
          .timeout(const Duration(seconds: 5))
          .whenComplete(() => downloads.removeListener(listener));
    }

    test('pauses honestly, resumes, and survives a restart', () async {
      final log = <String>[];
      var drop = true;
      final first = queue(log: log, interrupt: () => drop);
      await first.load();
      final steps = first.catalog!.books.firstWhere(
        (b) => b.title == 'Steps to Christ',
      );
      final seen = <TopShelfStage>[];
      first.addListener(() {
        if (first.progress[steps.id] case final p?) seen.add(p.stage);
      });
      await first.request(steps);
      await waitForDownload(first, steps.id, TopShelfStage.failed);
      expect(first.progress[steps.id]!.stage, TopShelfStage.failed);
      expect(first.progress[steps.id]!.message, contains('Resume'));
      expect(seen, contains(TopShelfStage.downloading));

      // The app is closed while paused: the book is still queued.
      drop = false;
      final restarted = queue(log: log);
      await restarted.load();
      await waitForDownload(restarted, steps.id, TopShelfStage.installed);
      expect(restarted.progress[steps.id]!.stage, TopShelfStage.installed);
      expect(
        restarted.progress[steps.id]!.libraryItemId,
        'item-Steps to Christ',
      );
      expect(log.where((l) => l.startsWith('import')), [
        'import Steps to Christ',
      ]);
      expect(log.where((l) => l.startsWith('cover')), [
        'cover item-Steps to Christ',
      ]);
      final onlineAgain = queue(log: log);
      await onlineAgain.load();
      expect(log.where((l) => l.startsWith('cover')), [
        'cover item-Steps to Christ',
      ]);

      // Installed books stay listed with no catalog or network.
      final offline = TopShelfDownloads(
        endpointFolder: () async => null,
        stagingFolder: () async => temp,
      );
      await offline.load();
      expect(offline.catalog, isNull);
      expect(offline.catalogProblem, contains('not open to this build'));
      expect(offline.progress[steps.id]!.stage, TopShelfStage.installed);
    });

    test(
      'an older downloaded edition does not receive the current cover',
      () async {
        final steps = TopShelfCatalog.verify(
          reviewed,
        ).books.firstWhere((book) => book.title == 'Steps to Christ');
        SharedPreferences.setMockInitialValues({
          'top_shelf_v2_installed': jsonEncode({steps.id: 'old-edition'}),
        });
        final log = <String>[];
        final downloads = queue(log: log, sameEdition: () => false);
        await downloads.load();

        expect(downloads.progress[steps.id], isNull);
        expect(log.where((entry) => entry.startsWith('cover')), isEmpty);
        expect(
          (await SharedPreferences.getInstance()).getString(
            'top_shelf_v2_installed',
          ),
          contains('old-edition'),
        );
      },
    );

    test('stored-text-only editions are never requested', () async {
      final log = <String>[];
      final downloads = queue(log: log);
      await downloads.load();
      final unavailable = downloads.catalog!.books.firstWhere(
        (b) => !b.available,
      );
      await downloads.request(unavailable);
      await pumpEventQueue();
      expect(downloads.progress[unavailable.id], isNull);
      expect(log, ['read /v2/catalog.json']);
    });
  });
}
