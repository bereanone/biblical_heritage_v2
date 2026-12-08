import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as image;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'journal_image.dart';
import 'journal_repository.dart';

class JournalLibraryImage {
  const JournalLibraryImage({
    required this.id,
    required this.title,
    required this.thumbnail,
    this.caption = '',
    this.scripture = '',
    this.tags = '',
    this.source = 'Personal image',
    this.asset,
  });

  final String id, title, caption, scripture, tags, source;
  final Uint8List thumbnail;
  final String? asset;
  bool get included => asset != null;

  bool matches(String query) {
    final text = '$title $caption $scripture $tags $source'.toLowerCase();
    return query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }

  JournalLibraryImage withDetails({
    required String title,
    required String caption,
    required String scripture,
    required String tags,
  }) => JournalLibraryImage(
    id: id,
    title: title.trim(),
    caption: caption.trim(),
    scripture: scripture.trim(),
    tags: tags.trim(),
    thumbnail: thumbnail,
    source: source,
    asset: asset,
  );

  Map<String, Object?> get details => {
    'title': title,
    'caption': caption,
    'scripture': scripture,
    'tags': tags,
  };

  static JournalLibraryImage row(Map<String, Object?> row) =>
      JournalLibraryImage(
        id: row['id'] as String,
        title: row['title'] as String,
        caption: row['caption'] as String,
        scripture: row['scripture'] as String,
        tags: row['tags'] as String,
        thumbnail: row['thumbnail'] as Uint8List,
      );
}

/// Originals selected by the user are never changed. The reusable copy and
/// thumbnail live in journal.sqlite, so the normal Journal backup includes them.
class JournalImageLibrary {
  JournalImageLibrary({JournalRepository? repository, AssetBundle? bundle})
    : repository = repository ?? JournalRepository.instance,
      bundle = bundle ?? rootBundle;

  final JournalRepository repository;
  final AssetBundle bundle;
  Future<List<JournalLibraryImage>>? _included;

  Future<List<JournalLibraryImage>> included() => _included ??= _loadIncluded()
      .catchError((Object error, StackTrace stack) {
        _included = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<List<JournalLibraryImage>> _loadIncluded() async {
    final catalog =
        jsonDecode(
              await bundle.loadString('assets/journal/included_images.json'),
            )
            as List;
    final result = <JournalLibraryImage>[];
    for (final raw in catalog.cast<Map<String, dynamic>>()) {
      final asset = raw['asset'] as String;
      final bytes = await bundle.load(asset);
      result.add(
        JournalLibraryImage(
          id: raw['id'] as String,
          title: raw['title'] as String,
          caption: raw['caption'] as String? ?? '',
          scripture: raw['scripture'] as String? ?? '',
          tags: raw['tags'] as String? ?? '',
          source: raw['source'] as String,
          asset: asset,
          thumbnail: bytes.buffer.asUint8List(
            bytes.offsetInBytes,
            bytes.lengthInBytes,
          ),
        ),
      );
    }
    return result;
  }

  Future<List<JournalLibraryImage>> personal() async =>
      (await (await repository.database).query(
        'image_library',
        columns: ['id', 'title', 'caption', 'scripture', 'tags', 'thumbnail'],
        orderBy: 'title COLLATE NOCASE, id',
      )).map(JournalLibraryImage.row).toList();

  Future<JournalLibraryImage> importImage(
    Uint8List original,
    String name,
  ) async {
    if (original.length > 25 * 1024 * 1024) {
      throw const FormatException('Choose a JPEG or PNG smaller than 25 MB.');
    }
    final id = sha256.convert(original).toString();
    final db = await repository.database;
    final existing = await db.query(
      'image_library',
      columns: ['id', 'title', 'caption', 'scripture', 'tags', 'thumbnail'],
      where: 'id=?',
      whereArgs: [id],
    );
    if (existing.isNotEmpty) return JournalLibraryImage.row(existing.single);
    final prepared = await compute(_prepareLibraryImage, original);
    final title = name.replaceFirst(
      RegExp(r'\.(jpe?g|png)$', caseSensitive: false),
      '',
    );
    final item = JournalLibraryImage(
      id: id,
      title: title.trim().isEmpty
          ? 'My image'
          : String.fromCharCodes(title.runes.take(200)),
      thumbnail: prepared['thumbnail']!,
    );
    await db.insert('image_library', {
      'id': id,
      ...item.details,
      'bytes': prepared['bytes'],
      'thumbnail': item.thumbnail,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    // A simultaneous import of the same file keeps the first saved details.
    return JournalLibraryImage.row(
      (await db.query(
        'image_library',
        columns: ['id', 'title', 'caption', 'scripture', 'tags', 'thumbnail'],
        where: 'id=?',
        whereArgs: [id],
      )).single,
    );
  }

  Future<void> updateDetails(JournalLibraryImage item) async {
    if (item.included) {
      throw StateError('Included images keep their original details.');
    }
    if (item.title.trim().isEmpty) {
      throw const FormatException('Enter an image title.');
    }
    final changed = await (await repository.database).update(
      'image_library',
      item.details,
      where: 'id=?',
      whereArgs: [item.id],
    );
    if (changed != 1) throw StateError('The image is no longer in My Images.');
  }

  Future<Uint8List> bytes(JournalLibraryImage item) async {
    if (item.asset case final String asset) {
      final data = await bundle.load(asset);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final rows = await (await repository.database).query(
      'image_library',
      columns: ['bytes'],
      where: 'id=?',
      whereArgs: [item.id],
    );
    if (rows.isEmpty) throw StateError('The image is no longer in My Images.');
    return rows.single['bytes'] as Uint8List;
  }

  Future<Map<String, Object>> insertion(
    JournalLibraryImage item, {
    bool caption = true,
  }) async {
    final prepare = item.asset?.endsWith('.jpg') == true
        ? _prepareCatalogJpeg
        : prepareJournalImage;
    final attributes = await compute(prepare, await bytes(item));
    attributes['alt'] = item.title;
    if (caption) {
      attributes['caption'] = [
        item.title,
        item.scripture,
        item.caption,
      ].where((s) => s.isNotEmpty).join(' — ');
    }
    return attributes;
  }
}

// The catalog JPEGs have already been sized for embedding in portable notes.
Map<String, Object> _prepareCatalogJpeg(Uint8List bytes) {
  if (bytes.length <= journalImageMaxBytes) {
    final info = image.JpegDecoder().startDecode(bytes);
    if (info != null &&
        info.width > 0 &&
        info.width <= journalImageMaxDimension &&
        info.height > 0 &&
        info.height <= journalImageMaxDimension) {
      return {
        'src': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        'width': info.width.clamp(1, 320),
      };
    }
  }
  return prepareJournalImage(bytes);
}

Map<String, Uint8List> _prepareLibraryImage(Uint8List original) {
  final attributes = prepareJournalImage(original);
  final prepared = readJournalImage(attributes['src'] as String)!;
  final decoded = image.decodeImage(prepared.bytes)!;
  final thumb = decoded.width > 240
      ? image.copyResize(decoded, width: 240)
      : decoded;
  return {'bytes': prepared.bytes, 'thumbnail': image.encodePng(thumb)};
}
