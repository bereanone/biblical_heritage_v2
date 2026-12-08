import 'dart:typed_data';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Read an original image without exceeding Android's SQLite cursor window.
Future<Map<String, Object?>?> readLibraryAssetBlob(
  DatabaseExecutor db,
  String hash,
) async {
  const chunkSize = 512 * 1024;
  final rows = await db.query(
    'library_asset_blobs',
    columns: ['sha256', 'byte_length', 'media_type'],
    where: 'sha256 = ?',
    whereArgs: [hash],
  );
  if (rows.isEmpty) return null;
  final metadata = rows.single;
  final data = Uint8List(metadata['byte_length'] as int);
  for (var offset = 0; offset < data.length; offset += chunkSize) {
    final rows = await db.rawQuery(
      'SELECT substr(data, ?, ?) AS chunk FROM library_asset_blobs '
      'WHERE sha256 = ?',
      [offset + 1, chunkSize, hash],
    );
    final chunk = rows.single['chunk'] as Uint8List;
    final end = offset + chunk.length;
    if (end != (offset + chunkSize).clamp(0, data.length)) {
      throw const FormatException('Incomplete embedded library image');
    }
    data.setRange(offset, end, chunk);
  }
  return {...metadata, 'data': data};
}
