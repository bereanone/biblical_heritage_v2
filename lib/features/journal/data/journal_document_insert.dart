import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'journal_page_setup.dart';

/// Creates a new note row with its portable style gallery and a fresh cursor.
Future<Map<String, Object?>> insertJournalDocument(
  DatabaseExecutor db, {
  required DateTime now,
  required Map<String, dynamic> position,
  required String title,
  required String html,
  required int? folderId,
  required JournalPageSetup pageSetup,
}) async {
  final row = <String, Object?>{
    'id': '${now.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}',
    'title': title,
    'html': html,
    'revision': 0,
    'updated': now.millisecondsSinceEpoch,
    'position': jsonEncode({...position, 'independentHeading': true}),
    'folder_id': folderId,
    'page_setup': pageSetup.isDefault ? null : jsonEncode(pageSetup.toJson()),
  };
  await db.insert('documents', row);
  return row;
}
