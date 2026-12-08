import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/bootstrap/optional_publisher_download.dart';

void main() {
  Future<(Directory, HttpServer)> fixture() async {
    final dir = await Directory.systemTemp.createTemp('optional-library-test-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    return (dir, server);
  }

  Map config(HttpServer server, Map<String, List<int>> files) => {
    'schema': 1,
    'mode': 'optional',
    'base': 'http://127.0.0.1:${server.port}/',
    'files': {
      for (final e in files.entries)
        e.key: [sha256.convert(e.value).toString(), e.value.length],
    },
  };
  test(
    'preparing optional content never downloads or blocks the core app',
    () async {
      final (dir, server) = await fixture();
      var requests = 0, activations = 0;
      Map<String, File> active = {};
      final bytes = utf8.encode('a publisher book');
      server.listen((r) async {
        requests++;
        r.response.add(bytes);
        await r.response.close();
      });
      final queue = OptionalPublisherDownload(
        config: config(server, {
          'assets/book': bytes,
          'assets/same-book': bytes,
        }),
        directory: dir,
        onVerified: (files) => active = files,
        onActivate: () async {
          activations++;
        },
      );
      await queue.prepare();
      expect(requests, 0);
      expect(queue.ready, false);
      expect(active, isEmpty);
      expect(queue.totalBytes, bytes.length);
      await queue.start();
      expect(requests, 1);
      expect(activations, 1);
      expect(queue.ready, true);
      expect(active.keys, containsAll(['assets/book', 'assets/same-book']));
      expect(await active['assets/book']!.readAsBytes(), bytes);
      final restored = OptionalPublisherDownload(
        config: queue.config,
        directory: dir,
        onVerified: (files) => active = files,
      );
      await restored.prepare();
      expect(restored.ready, true);
      expect(requests, 1);
    },
  );
  test(
    'failed verification and failed activation keep existing data intact and retry only missing bytes',
    () async {
      final (dir, server) = await fixture();
      final bytes = utf8.encode('verified library bytes');
      var corrupt = true, requests = 0, failInstall = true;
      Map<String, File> active = {};
      final userNote = File('${dir.path}/my-note.html');
      await userNote.writeAsString('My own words');
      server.listen((r) async {
        requests++;
        r.response.add(corrupt ? List.filled(bytes.length, 0) : bytes);
        await r.response.close();
      });
      final queue = OptionalPublisherDownload(
        config: config(server, {'assets/book': bytes}),
        directory: dir,
        onVerified: (f) => active = f,
        onActivate: () async {
          if (failInstall) throw StateError('fixture installer failure');
        },
      );
      await queue.prepare();
      await queue.start();
      expect(queue.phase, OptionalDownloadPhase.failed);
      expect(active, isEmpty);
      expect(requests, 1);
      corrupt = false;
      await queue.start();
      expect(queue.phase, OptionalDownloadPhase.failed);
      expect(active, isEmpty);
      expect(requests, 2);
      failInstall = false;
      await queue.start();
      expect(queue.ready, true);
      expect(requests, 2);
      expect(await userNote.readAsString(), 'My own words');
      final target = active['assets/book']!;
      await target.writeAsBytes(List.filled(bytes.length, 1));
      await target.setLastModified(
        DateTime.now().add(const Duration(seconds: 2)),
      );
      final reopened = OptionalPublisherDownload(
        config: queue.config,
        directory: dir,
        onVerified: (_) {},
      );
      await reopened.prepare();
      expect(reopened.ready, false);
    },
  );
  test(
    'pause retains partial bytes; a restarted queue resumes using Range',
    () async {
      final (dir, server) = await fixture();
      final bytes = List.generate(128, (i) => i), ranges = <String?>[];
      var first = true;
      server.listen((r) async {
        final range = r.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        var offset = range == null
            ? 0
            : int.parse(range.substring(6).split('-').first);
        if (range != null) {
          r.response.statusCode = 206;
          r.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $offset-${bytes.length - 1}/${bytes.length}',
          );
        }
        r.response.contentLength = bytes.length - offset;
        try {
          if (first) {
            first = false;
            r.response.bufferOutput = false;
            // Establish the response before the throttled progress interval.
            r.response.add(bytes.sublist(0, 1));
            await r.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 150));
            r.response.add(bytes.sublist(1, 32));
            await r.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 150));
            r.response.add(bytes.sublist(32));
          } else {
            r.response.add(bytes.sublist(offset));
          }
          await r.response.close();
        } catch (_) {
          /* The fixture client deliberately pauses this response. */
        }
      });
      final cfg = config(server, {'assets/book': bytes});
      final queue = OptionalPublisherDownload(
        config: cfg,
        directory: dir,
        onVerified: (_) {},
      );
      queue.addListener(() {
        if (queue.receivedBytes >= 32 &&
            queue.phase == OptionalDownloadPhase.downloading) {
          queue.pause();
        }
      });
      await queue.prepare();
      await queue.start();
      expect(queue.phase, OptionalDownloadPhase.paused);
      final restored = OptionalPublisherDownload(
        config: cfg,
        directory: dir,
        onVerified: (_) {},
      );
      await restored.prepare();
      expect(restored.phase, OptionalDownloadPhase.paused);
      await restored.start();
      expect(restored.ready, true);
      expect(ranges.length, 2);
      expect(ranges.last, 'bytes=32-');
    },
  );
  test(
    'unsafe object paths, inconsistent sizes and insecure origins are rejected',
    () async {
      final (dir, server) = await fixture();
      final cfg = config(server, {
        'assets/book': [1, 2, 3],
      });
      for (final bad in [
        {...cfg, 'base': 'http://outside.example/'},
        {
          ...cfg,
          'files': {
            'assets/../private': ['a' * 64, 3],
          },
        },
        {
          ...cfg,
          'files': {
            'assets/a': ['a' * 64, 3],
            'assets/b': ['a' * 64, 4],
          },
        },
      ]) {
        expect(
          () => OptionalPublisherDownload(
            config: bad,
            directory: dir,
            onVerified: (_) {},
          ),
          throwsFormatException,
        );
      }
    },
  );
}
