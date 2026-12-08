import 'dart:io';
import 'dart:typed_data';

/// Resolves and fetches Pioneer EPUB sources without installing library data.
///
/// Keep source policy here so another reviewed source can be introduced without
/// changing book identity, EPUB validation, or activation.
class PioneerArchiveOrgDownloadSource {
  PioneerArchiveOrgDownloadSource({HttpClient Function()? clientFactory})
    : _client = (clientFactory ?? HttpClient.new)() {
    _client.autoUncompress = true;
    _client.userAgent = 'StudyBible2 Pioneer Library Downloader';
  }

  final HttpClient _client;

  static Uri uriFor({required String identifier, required String fileName}) =>
      Uri.parse(
        'https://archive.org/download/$identifier/'
        '${Uri.encodeComponent(fileName)}',
      );

  static bool isTrustedDownloadUri(Uri uri) =>
      uri.scheme == 'https' && uri.host.toLowerCase() == 'archive.org';

  /// A missing derivative is unavailable; other HTTP failures remain errors.
  Future<Uint8List?> download(
    Uri uri, {
    required void Function() checkCancelled,
  }) async {
    checkCancelled();
    if (!isTrustedDownloadUri(uri)) {
      throw ArgumentError.value(
        uri,
        'uri',
        'Untrusted Pioneer download source',
      );
    }
    final request = await _client.getUrl(uri);
    request.followRedirects = true;
    request.maxRedirects = 5;
    final response = await request.close();
    if (response.statusCode == HttpStatus.notFound) return null;
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode} for $uri');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      checkCancelled();
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  void close() => _client.close(force: true);
}
