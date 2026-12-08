import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/features/library/data/publisher_top_shelf.dart';

class _Manifest extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    Uint8List.fromList(utf8.encode('{"top_shelf":["second","first"]}')),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;
  final assets = _Manifest();
  const key = 'elibrary_top_shelf_v1';

  Future<List<dynamic>> shelf() async {
    final rows = await db.query(
      'app_settings',
      where: 'key=?',
      whereArgs: [key],
    );
    return jsonDecode(rows.single['value'] as String) as List;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT)',
    );
  });
  tearDown(() async => db.close());

  test(
    'puts verified available books on a new shelf in publisher order',
    () async {
      await PublisherTopShelf.offer(db, {'first', 'second'}, assets: assets);
      expect(await shelf(), ['second', 'first']);
    },
  );

  test(
    'keeps existing shortcuts and offers newly available titles only once',
    () async {
      await db.insert('app_settings', {'key': key, 'value': '["personal"]'});
      await PublisherTopShelf.offer(db, {'second'}, assets: assets);
      expect(await shelf(), ['personal', 'second']);
      await db.update(
        'app_settings',
        {'value': '["personal"]'},
        where: 'key=?',
        whereArgs: [key],
      );
      await PublisherTopShelf.offer(db, {'first', 'second'}, assets: assets);
      expect(await shelf(), ['personal', 'first']);
    },
  );

  test(
    'removes only automatically offered pilot copies from the shelf',
    () async {
      SharedPreferences.setMockInitialValues({
        'top_shelf_v2_installed': jsonEncode({
          'downloaded': 'cloud-copy',
          'manually-pinned': 'manual-copy',
          'unavailable': 'missing-copy',
        }),
      });
      await db.insert('app_settings', {
        'key': key,
        'value': '["personal","cloud-copy","manual-copy"]',
      });
      await db.insert('app_settings', {
        'key': 'elibrary_publisher_shelf_offered_v1',
        'value': '["cloud-copy"]',
      });
      await PublisherTopShelf.offer(db, {
        'first',
        'second',
        'cloud-copy',
        'manual-copy',
        'outside-book',
      }, assets: assets);
      expect(await shelf(), ['personal', 'manual-copy', 'second', 'first']);
    },
  );
}
