import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// Hash every Word package part that can carry editable document content.
String journalWordDigest(Archive archive) {
  final bytes = BytesBuilder(copy: false);
  final names =
      archive.files
          .where((part) => part.isFile && part.name.startsWith('word/'))
          .map((part) => part.name)
          .toList()
        ..sort();
  for (final name in names) {
    final part = archive.findFile(name)!;
    bytes.add(utf8.encode('$name:${part.size}:'));
    bytes.add(part.content);
  }
  return sha256.convert(bytes.takeBytes()).toString();
}

bool journalWordDigestMatches(Archive archive, String digest) =>
    digest == journalWordDigest(archive) ||
    (!_hasLegacyUntrackedContent(archive) &&
        digest == _legacyWordDigest(archive));

// Older Journal files did not hash headers, footers, or other Word content.
// Trust that hash only when none of those parts exist in the package.
bool _hasLegacyUntrackedContent(Archive archive) => archive.files.any(
  (part) =>
      part.isFile &&
      (RegExp(
            r'^word/(?:header|footer|comments|charts/|embeddings/)',
          ).hasMatch(part.name) ||
          RegExp(
            r'^word/_rels/(?:header|footer|comments)',
          ).hasMatch(part.name)),
);

String _legacyWordDigest(Archive archive) {
  final bytes = BytesBuilder(copy: false);
  final media =
      archive.files
          .where((part) => part.isFile && part.name.startsWith('word/media/'))
          .map((part) => part.name)
          .toList()
        ..sort();
  for (final name in [
    'word/document.xml',
    'word/_rels/document.xml.rels',
    'word/styles.xml',
    'word/numbering.xml',
    'word/theme/theme1.xml',
    'word/footnotes.xml',
    'word/endnotes.xml',
    ...media,
  ]) {
    final part = archive.findFile(name);
    if (part != null) {
      bytes.add(utf8.encode('${part.size}:'));
      bytes.add(part.content);
    }
  }
  return sha256.convert(bytes.takeBytes()).toString();
}
