import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/utilities/data/pioneer_archive_org_download_source.dart';
import 'package:studybible2/features/utilities/data/pioneer_archive_org_install_service.dart';

void main() {
  final uri = PioneerArchiveOrgDownloadSource.uriFor(
    identifier: 'adventist-pioneer-authors-smith',
    fileName: 'Daniel & Revelation.epub',
  );
  late _Client client;
  late PioneerArchiveOrgDownloadSource source;

  setUp(() {
    client = _Client();
    source = PioneerArchiveOrgDownloadSource(clientFactory: () => client);
  });
  tearDown(() => source.close());

  test('resolves the exact manifest filename as one URL component', () {
    expect(uri.host, 'archive.org');
    expect(uri.pathSegments, [
      'download',
      'adventist-pioneer-authors-smith',
      'Daniel & Revelation.epub',
    ]);
    final encoded = PioneerArchiveOrgDownloadSource.uriFor(
      identifier: 'author',
      fileName: 'book #1? /%.epub',
    );
    expect(encoded.pathSegments.last, 'book #1? /%.epub');
    expect(encoded.hasQuery, isFalse);
    expect(encoded.hasFragment, isFalse);
  });

  test('preserves client settings and combines streamed bytes', () async {
    client.response = _Response(
      HttpStatus.ok,
      Stream.fromIterable([
        [80, 75],
        [3, 4],
      ]),
    );
    final bytes = await source.download(uri, checkCancelled: () {});
    expect(bytes, [80, 75, 3, 4]);
    expect(client.requested, uri);
    expect(client.autoUncompress, isTrue);
    expect(client.userAgent, 'StudyBible2 Pioneer Library Downloader');
    expect(client.request.followRedirects, isTrue);
    expect(client.request.maxRedirects, 5);
  });

  test('404 remains unavailable', () async {
    client.response = _Response(HttpStatus.notFound, const Stream.empty());
    expect(await source.download(uri, checkCancelled: () {}), isNull);
  });

  test('other HTTP failures remain errors', () async {
    client.response = _Response(
      HttpStatus.serviceUnavailable,
      const Stream.empty(),
    );
    await expectLater(
      source.download(uri, checkCancelled: () {}),
      throwsA(
        isA<HttpException>().having(
          (error) => error.message,
          'message',
          contains('503'),
        ),
      ),
    );
  });

  test('rejects unsupported sources before requesting them', () async {
    for (final url in [
      'http://archive.org/book.epub',
      'https://archive.org.example/book.epub',
      'https://example.com/book.epub',
    ]) {
      await expectLater(
        source.download(Uri.parse(url), checkCancelled: () {}),
        throwsArgumentError,
      );
    }
    expect(client.requested, isNull);
  });

  test('cancelled work makes no request', () async {
    await expectLater(
      source.download(
        uri,
        checkCancelled: () {
          throw const PioneerArchiveOrgInstallCancelled();
        },
      ),
      throwsA(isA<PioneerArchiveOrgInstallCancelled>()),
    );
    expect(client.requested, isNull);
  });

  test('cancellation interrupts a partially received book', () async {
    var cancelled = false;
    Stream<List<int>> chunks() async* {
      yield [80, 75];
      cancelled = true;
      yield [3, 4];
    }

    client.response = _Response(HttpStatus.ok, chunks());
    await expectLater(
      source.download(
        uri,
        checkCancelled: () {
          if (cancelled) throw const PioneerArchiveOrgInstallCancelled();
        },
      ),
      throwsA(isA<PioneerArchiveOrgInstallCancelled>()),
    );
  });

  test('network stream errors propagate without partial bytes', () async {
    client.response = _Response(
      HttpStatus.ok,
      Stream.error(const SocketException('Connection lost')),
    );
    await expectLater(
      source.download(uri, checkCancelled: () {}),
      throwsA(isA<SocketException>()),
    );
  });

  test('closing releases the HTTP client', () {
    source.close();
    expect(client.closedForcefully, isTrue);
  });
}

class _Client extends Fake implements HttpClient {
  @override
  bool autoUncompress = false;
  @override
  String? userAgent;
  Uri? requested;
  bool closedForcefully = false;
  _Response response = _Response(HttpStatus.ok, const Stream.empty());
  late final request = _Request(this);

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested = url;
    return request;
  }

  @override
  void close({bool force = false}) => closedForcefully = force;
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.client);
  final _Client client;
  @override
  bool followRedirects = false;
  @override
  int maxRedirects = 0;

  @override
  Future<HttpClientResponse> close() async => client.response;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, this.chunks);
  @override
  final int statusCode;
  final Stream<List<int>> chunks;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => chunks.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
