import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Only reviewed catalog versions and their exact bytes are accepted. Each
/// listed book file is then verified against its own SHA-256.
const topShelfReleaseId = 'top-shelf-public-v2';
const topShelfCatalogSha256 =
    '5d08426509c575c7a4839c3dba58e1a62567e710e59da9eb855c670dd93d859a';
const _reviewedCatalogs = {
  topShelfReleaseId: topShelfCatalogSha256,
  'top-shelf-preview-v3':
      '19c93d906294c41a28532053c6febafcb01544ceb0b03c79b671c58718e035f4',
};

/// Where the catalog and its objects are read from. Public access is off, so a
/// test device supplies a short-lived read link or private endpoint in a local
/// file; nothing here is compiled into the app, and it is never logged.
class TopShelfEndpoint {
  TopShelfEndpoint({this.base, this.authorization, Map<String, Uri>? signed})
    : signed = signed ?? const {};

  /// Device-only pilot file name, read from the app's own storage.
  static const fileName = 'top_shelf_pilot.json';

  final Uri? base;
  final String? authorization;
  final Map<String, Uri> signed;

  static TopShelfEndpoint? parse(String text) {
    final raw = jsonDecode(text);
    if (raw is! Map) return null;
    final base = secure(raw['base']);
    final signed = <String, Uri>{
      if (raw['signed'] case final Map links)
        for (final entry in links.entries)
          if (entry.key is String && secure(entry.value) != null)
            entry.key as String: secure(entry.value)!,
    };
    if (base == null && signed.isEmpty) return null;
    final auth = raw['authorization'];
    return TopShelfEndpoint(
      base: base == null || base.path.endsWith('/')
          ? base
          : base.replace(path: '${base.path}/'),
      authorization: auth is String && auth.isNotEmpty ? auth : null,
      signed: signed,
    );
  }

  static Uri? secure(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  static Future<TopShelfEndpoint?> load(Directory? folder) async {
    if (folder == null) return null;
    try {
      return parse(await File('${folder.path}/$fileName').readAsString());
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// [path] is relative to the release root, e.g. `catalog.json`.
  Uri? resolve(String path) => signed[path] ?? base?.resolve(path);

  Map<String, String> get headers => {
    HttpHeaders.authorizationHeader: ?authorization,
  };
}

typedef TopShelfAsset = ({
  String path,
  String sha256,
  int bytes,
  String mediaType,
});

/// One approved edition. [book] is null when this app cannot open its format.
class TopShelfBook {
  const TopShelfBook({
    required this.id,
    required this.title,
    required this.author,
    required this.book,
    required this.cover,
  });

  final String id, title, author;
  final TopShelfAsset? book;
  final TopShelfAsset? cover;

  bool get available => book != null;
  int get bytes => (book?.bytes ?? 0) + (cover?.bytes ?? 0);
  String? get unavailableReason => available
      ? null
      : 'This edition is a stored-text export that this app version cannot open yet.';
}

class TopShelfCatalog {
  const TopShelfCatalog({required this.books, required this.audioIncluded});

  final List<TopShelfBook> books;

  /// False for v2: no recording is cleared for download with these books.
  final bool audioIncluded;

  /// Accepts only the reviewed catalog bytes.
  static TopShelfCatalog verify(List<int> bytes) {
    final digest = sha256.convert(bytes).toString();
    if (!_reviewedCatalogs.containsValue(digest)) {
      throw const FormatException(
        'This Top Shelf catalog is not the reviewed release.',
      );
    }
    final raw = jsonDecode(utf8.decode(bytes)) as Map;
    if (_reviewedCatalogs[raw['release_id']] != digest) {
      throw const FormatException('Unexpected Top Shelf release');
    }
    return parse(raw);
  }

  static TopShelfCatalog parse(Map raw) {
    if (!_reviewedCatalogs.containsKey(raw['release_id'])) {
      throw const FormatException('Unexpected Top Shelf release');
    }
    final books = [
      for (final row in (raw['books'] as List).whereType<Map>())
        TopShelfBook(
          id: row['id'] as String,
          title: row['title'] as String,
          author: (row['author'] as String?) ?? '',
          book: _asset(row['assets'] as List, 'book', 'application/epub+zip'),
          cover: _asset(row['assets'] as List, 'cover', 'image/'),
        ),
    ];
    final audio = raw['audio'];
    return TopShelfCatalog(
      books: books,
      audioIncluded: audio is Map && audio['included'] == true,
    );
  }

  /// A pinned object of [role]; its path must be the content-addressed name.
  static TopShelfAsset? _asset(List assets, String role, String type) {
    for (final row in assets.whereType<Map>()) {
      final path = row['object'], digest = row['sha256'], size = row['bytes'];
      final mediaType = row['media_type'];
      if (row['role'] == role &&
          mediaType is String &&
          mediaType.startsWith(type) &&
          path is String &&
          path.startsWith('objects/sha256/') &&
          !path.contains('..') &&
          digest is String &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) &&
          path.endsWith('/$digest') &&
          size is int &&
          size > 0) {
        return (path: path, sha256: digest, bytes: size, mediaType: mediaType);
      }
    }
    return null;
  }
}
