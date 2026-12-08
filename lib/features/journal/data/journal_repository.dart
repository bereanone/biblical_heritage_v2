import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/bootstrap/sandbox_bootstrap.dart';
import 'journal_page_setup.dart';
import 'journal_conflict_draft.dart';
import 'journal_document_insert.dart';
import 'journal_preserved_html.dart';

class JournalDocument {
  const JournalDocument({
    required this.id,
    required this.title,
    required this.html,
    required this.revision,
    required this.updated,
    this.position = '{}',
    this.folderId,
    this.pinned = false,
    this.originalFileName,
    this.originalFilePath,
    this.pageSetup = const JournalPageSetup(),
  });
  final JournalPageSetup pageSetup;
  final String id, title, html, position;
  final String? originalFileName, originalFilePath;
  final int revision, updated;
  final int? folderId;
  final bool pinned;
  // Old versions painted the note name as a heading outside the document.
  // Materialize that heading on read so the first rename or edit can save
  // the two independently. Untouched rows keep their original stored bytes.
  factory JournalDocument.row(Map<String, Object?> row) {
    final title = row['title'] as String, body = row['html'] as String;
    final position = decodePosition(row['position'] as String);
    final heading = position['independentHeading'] == true
        ? ''
        : legacyHeading(title, body);
    if (heading.isNotEmpty) {
      for (final key in ['from', 'to']) {
        final offset = position[key];
        if (offset is int) position[key] = offset + title.length + 2;
      }
    }
    position['independentHeading'] = true;
    final original = decodePosition(row['word_original'] as String? ?? '{}');
    final originalPath = original['path'] is String
        ? original['path'] as String
        : null;
    final originalName = original['name'] is String
        ? original['name'] as String
        : null;
    return JournalDocument(
      id: row['id'] as String,
      title: title,
      html: heading + body,
      revision: row['revision'] as int,
      updated: row['updated'] as int,
      position: jsonEncode(position),
      folderId: row['folder_id'] as int?,
      pinned: (row['pinned'] as int? ?? 0) != 0,
      originalFileName: originalName?.trim().isNotEmpty == true
          ? originalName
          : originalPath == null
          ? null
          : p.basename(originalPath),
      originalFilePath: originalPath,
      pageSetup: pageSetupFromRow(row),
    );
  }

  static Map<String, dynamic> decodePosition(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      /* Old cursor data may be empty. */
    }
    return {};
  }

  static String legacyHeading(String name, String body) {
    if (journalIsCompleteHtml(body) ||
        name.trim().isEmpty ||
        name == 'Untitled note' ||
        RegExp(r'^\s*<h[1-6]\b', caseSensitive: false).hasMatch(body))
      return '';
    return '<h1>${const HtmlEscape().convert(name)}</h1>';
  }

  static JournalPageSetup pageSetupFromRow(Map<String, Object?> row) {
    final encoded = row['page_setup'] as String?;
    return JournalPageSetup.fromJson(
      encoded == null ? null : jsonDecode(encoded),
    );
  }
}

class JournalFolder {
  const JournalFolder({required this.id, required this.name, this.parentId});

  final int id;
  final String name;
  final int? parentId;

  factory JournalFolder.row(Map<String, Object?> row) => JournalFolder(
    id: row['id'] as int,
    name: row['name'] as String,
    parentId: row['parent_id'] as int?,
  );
}

enum JournalAnnotationKind { answer, marginNote }

class JournalLessonAnnotation {
  const JournalLessonAnnotation({
    required this.date,
    required this.block,
    required this.kind,
    required this.anchor,
    required this.text,
  });

  final DateTime date;
  final int block;
  final JournalAnnotationKind kind;
  final String anchor, text;

  factory JournalLessonAnnotation.row(Map<String, Object?> row) =>
      JournalLessonAnnotation(
        date: DateTime.parse(row['lesson_date'] as String),
        block: row['block'] as int,
        kind: JournalAnnotationKind.values.byName(row['kind'] as String),
        anchor: row['anchor'] as String,
        text: row['text'] as String,
      );
}

/// Links carry identity and provenance, never a second copy of the document.
class JournalContext {
  const JournalContext(this.key, this.label, {this.uri = ''});
  final String key, label, uri;
  factory JournalContext.tag(String tag) =>
      JournalContext('tag:${tag.trim().toLowerCase()}', '# $tag');
  static String verseKey(int book, int chapter, int verse) =>
      'verse:$book:$chapter:$verse';
  factory JournalContext.verse(
    int book,
    int chapter,
    int verse,
    String label,
  ) => JournalContext(verseKey(book, chapter, verse), label);
  static String libraryPrefix(String itemId) =>
      'elibrary:${Uri.encodeComponent(itemId)}:';
  factory JournalContext.library(
    String itemId,
    String location,
    String label,
  ) => JournalContext('${libraryPrefix(itemId)}$location', label);
  bool get isStudyLocation =>
      key.startsWith('verse:') || key.startsWith('elibrary:');
  factory JournalContext.lesson(DateTime day) {
    final date = day.toIso8601String().substring(0, 10);
    return JournalContext(
      'lesson:$date',
      'Sabbath School · $date',
      uri: 'studybible://lesson/$date',
    );
  }
  factory JournalContext.promise(int number, String reference) =>
      JournalContext(
        'promise:$number',
        'Promise · $reference',
        uri: 'studybible://promise/$number',
      );
}

class JournalConflict implements Exception {
  const JournalConflict({this.draftId});
  final int? draftId; // The Version History row holding this session's draft.
  @override
  String toString() =>
      'This note changed in another workspace. Your latest writing is kept as a Conflicting draft in Version History. Review Versions to choose what to keep.';
}

class JournalRepository {
  JournalRepository({this.databasePath, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;
  static const schemaVersion = 9;
  static const historyRetention = Duration(days: 90);
  static const maxHistoryVersions = 100;
  final DateTime Function() _now;
  static final instance = JournalRepository();
  final studyLocationsChanged = ValueNotifier<int>(0);
  final String? databasePath;
  Future<Database>? _opening;
  Future<void>? _restoreFinished;

  Future<String> resolvedDatabasePath() async =>
      databasePath ??
      p.join(
        (await getApplicationSupportDirectory()).path,
        'Journal',
        'journal.sqlite',
      );

  Future<Database> get database async {
    while (_restoreFinished != null) {
      await _restoreFinished;
    }
    return _opening ??= _open();
  }

  Future<void> withClosedDatabaseForRestore(
    Future<void> Function() restore,
  ) async {
    if (_restoreFinished != null) {
      throw StateError('A Journal restore is already in progress.');
    }
    final completion = Completer<void>();
    _restoreFinished = completion.future;
    try {
      final opening = _opening;
      _opening = null;
      Database? open;
      try {
        open = await opening;
      } catch (_) {
        // An unavailable current Journal must not prevent restoring a valid one.
      }
      await open?.close();
      await restore();
    } finally {
      _restoreFinished = null;
      completion.complete();
    }
    studyLocationsChanged.value++;
  }

  Future<Database> _open() async {
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      SandboxBootstrap.ensureSqfliteInitializedOnce();
    }
    final path = await resolvedDatabasePath();
    await Directory(p.dirname(path)).create(recursive: true);
    return openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute('PRAGMA synchronous = FULL');
      },
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE documents (id TEXT PRIMARY KEY, title TEXT NOT NULL, html TEXT NOT NULL, revision INTEGER NOT NULL, updated INTEGER NOT NULL, position TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE contexts (document_id TEXT NOT NULL REFERENCES documents(id), context_key TEXT NOT NULL, label TEXT NOT NULL, uri TEXT NOT NULL, PRIMARY KEY(document_id, context_key))',
        );
        await db.execute(
          'CREATE TABLE layout (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
        await _addFolders(db);
        await _addLessonAnnotations(db);
        await _addTrash(db);
        await _addWordVersions(db);
        await _addSavedFileSnapshot(db);
        await _addPageSetup(db);
        await _addImageLibrary(db);
        await _addPinned(db);
      },
      onOpen: (db) async {
        await db.transaction((txn) => _pruneHistory(txn));
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) await _addFolders(db);
        if (oldVersion < 3) await _addLessonAnnotations(db);
        if (oldVersion < 4) await _addTrash(db);
        if (oldVersion < 5) await _addWordVersions(db);
        if (oldVersion < 6) await _addSavedFileSnapshot(db);
        if (oldVersion < 7) await _addPageSetup(db);
        if (oldVersion < 8) await _addImageLibrary(db);
        if (oldVersion < 9) await _addPinned(db);
      },
    );
  }

  Future<void> _addFolders(Database db) async {
    await db.execute(
      'CREATE TABLE folders (id INTEGER PRIMARY KEY, name TEXT NOT NULL, parent_id INTEGER REFERENCES folders(id))',
    );
    await db.execute(
      'CREATE UNIQUE INDEX folders_sibling_name ON folders (COALESCE(parent_id, 0), name COLLATE NOCASE)',
    );
    await db.execute(
      'ALTER TABLE documents ADD COLUMN folder_id INTEGER REFERENCES folders(id)',
    );
    await db.execute(
      'CREATE TABLE lesson_readings (date TEXT PRIMARY KEY, title TEXT NOT NULL, content TEXT NOT NULL)',
    );
  }

  Future<void> _addImageLibrary(Database db) => db.execute(
    'CREATE TABLE image_library ('
    'id TEXT PRIMARY KEY, title TEXT NOT NULL, caption TEXT NOT NULL, '
    'scripture TEXT NOT NULL, tags TEXT NOT NULL, '
    'bytes BLOB NOT NULL, thumbnail BLOB NOT NULL)',
  );

  Future<void> _addPinned(Database db) => db.execute(
    'ALTER TABLE documents ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0',
  );

  Future<void> _addPageSetup(Database db) async {
    await db.execute('ALTER TABLE documents ADD COLUMN page_setup TEXT');
    await db.execute('ALTER TABLE recovery ADD COLUMN page_setup TEXT');
  }

  String? _encodePageSetup(JournalPageSetup setup) =>
      setup.isDefault ? null : jsonEncode(setup.toJson());

  Future<void> _addTrash(Database db) =>
      db.execute('ALTER TABLE documents ADD COLUMN trashed_at INTEGER');

  Future<void> _addWordVersions(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS recovery (id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'document_id TEXT NOT NULL REFERENCES documents(id), title TEXT NOT NULL, '
      'html TEXT NOT NULL, saved INTEGER NOT NULL, reason TEXT NOT NULL)',
    );
    await db.execute('ALTER TABLE documents ADD COLUMN word_original TEXT');
    await db.execute('ALTER TABLE recovery ADD COLUMN document_snapshot TEXT');
  }

  Future<void> _addSavedFileSnapshot(Database db) async {
    await db.execute(
      'ALTER TABLE documents ADD COLUMN saved_file_snapshot TEXT',
    );
    // Keep the current external baseline independently of the history limit.
    await db.execute("""
      UPDATE documents SET saved_file_snapshot = (
        SELECT document_snapshot FROM recovery
        WHERE document_id = documents.id
          AND reason IN ('Opened original', 'Saved to original')
          AND document_snapshot IS NOT NULL
        ORDER BY id DESC LIMIT 1
      ) WHERE word_original IS NOT NULL
      """);
  }

  Future<({String reference, String? snapshot})?> savedFile(String id) async {
    final row = (await (await database).query(
      'documents',
      columns: ['word_original', 'saved_file_snapshot'],
      where: 'id=?',
      whereArgs: [id],
    )).firstOrNull;
    final reference = row?['word_original'] as String?;
    return reference == null
        ? null
        : (
            reference: reference,
            snapshot: row?['saved_file_snapshot'] as String?,
          );
  }

  // The historical column name is retained to preserve existing databases.
  // References now support both editable Word and rendered PDF destinations.
  Future<String?> wordOriginal(String id) async {
    final rows = await (await database).query(
      'documents',
      columns: ['word_original'],
      where: 'id=?',
      whereArgs: [id],
    );
    return rows.firstOrNull?['word_original'] as String?;
  }

  // Reconnecting grants access to an already saved file. Only the reference
  // changes, and only if this is still the save the user is reconnecting.
  Future<bool> reconnectSavedFile(
    String id,
    String receipt,
    String original,
  ) async {
    return await (await database).update(
          'documents',
          {'word_original': original},
          where: 'id=? AND word_original=?',
          whereArgs: [id, receipt],
        ) ==
        1;
  }

  Future<void> recordWordSave(
    JournalDocument note, {
    required String original,
    required String snapshot,
  }) async {
    await (await database).transaction((txn) async {
      await txn.update(
        'documents',
        {'word_original': original, 'saved_file_snapshot': snapshot},
        where: 'id=?',
        whereArgs: [note.id],
      );
      await _recordWordVersion(
        txn,
        note.id,
        note.title,
        note.html,
        'Saved to original',
        snapshot,
      );
    });
  }

  Future<void> _recordWordVersion(
    DatabaseExecutor db,
    String id,
    String title,
    String html,
    String reason,
    String? snapshot, {
    JournalPageSetup pageSetup = const JournalPageSetup(),
  }) async {
    final now = _now().millisecondsSinceEpoch;
    final encodedSetup = _encodePageSetup(pageSetup);
    final latest = await db.query(
      'recovery',
      where: 'document_id=?',
      whereArgs: [id],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (latest.isNotEmpty &&
        latest.first['title'] == title &&
        latest.first['html'] == html &&
        latest.first['reason'] == reason &&
        latest.first['document_snapshot'] == snapshot &&
        latest.first['page_setup'] == encodedSetup) {
      // An unchanged save must not add another full document snapshot.
      await db.update(
        'recovery',
        {'saved': now},
        where: 'id=?',
        whereArgs: [latest.first['id']],
      );
      await _pruneHistory(db, documentId: id);
      return;
    }
    await db.insert('recovery', {
      'document_id': id,
      'title': title,
      'html': html,
      'saved': now,
      'reason': reason,
      'document_snapshot': snapshot,
      'page_setup': encodedSetup,
    });
    await _pruneHistory(db, documentId: id);
  }

  Future<void> _pruneHistory(DatabaseExecutor db, {String? documentId}) async {
    await db.delete(
      'recovery',
      where: 'saved < ?',
      whereArgs: [_now().subtract(historyRetention).millisecondsSinceEpoch],
    );
    final documents = documentId == null
        ? await db.rawQuery('SELECT DISTINCT document_id FROM recovery')
        : [
            {'document_id': documentId},
          ];
    for (final document in documents) {
      await db.rawDelete(
        'DELETE FROM recovery WHERE document_id=? AND id NOT IN '
        '(SELECT id FROM recovery WHERE document_id=? ORDER BY id DESC LIMIT ?)',
        [document['document_id'], document['document_id'], maxHistoryVersions],
      );
    }
  }

  Future<void> _addLessonAnnotations(Database db) => db.execute(
    'CREATE TABLE lesson_annotations ('
    'document_id TEXT NOT NULL REFERENCES documents(id), '
    'lesson_date TEXT NOT NULL, block INTEGER NOT NULL, kind TEXT NOT NULL, '
    'anchor TEXT NOT NULL, text TEXT NOT NULL, '
    'PRIMARY KEY(document_id, lesson_date, block, kind))',
  );

  Future<List<JournalLessonAnnotation>> lessonAnnotations(
    String documentId, {
    DateTime? day,
  }) async {
    final rows = await (await database).query(
      'lesson_annotations',
      where: day == null ? 'document_id=?' : 'document_id=? AND lesson_date=?',
      whereArgs: [
        documentId,
        if (day != null) day.toIso8601String().substring(0, 10),
      ],
      orderBy: 'lesson_date, block, kind',
    );
    return rows.map(JournalLessonAnnotation.row).toList();
  }

  Future<void> saveLessonAnnotation(
    String documentId,
    JournalLessonAnnotation annotation,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await _writeLessonAnnotation(txn, documentId, annotation);
      if (annotation.text.trim().isNotEmpty) {
        await _link(txn, documentId, JournalContext.lesson(annotation.date));
      }
    });
  }

  Future<void> _writeLessonAnnotation(
    DatabaseExecutor db,
    String documentId,
    JournalLessonAnnotation annotation,
  ) async {
    final day = annotation.date.toIso8601String().substring(0, 10);
    if (annotation.text.trim().isEmpty) {
      await db.delete(
        'lesson_annotations',
        where: 'document_id=? AND lesson_date=? AND block=? AND kind=?',
        whereArgs: [documentId, day, annotation.block, annotation.kind.name],
      );
    } else {
      await db.insert('lesson_annotations', {
        'document_id': documentId,
        'lesson_date': day,
        'block': annotation.block,
        'kind': annotation.kind.name,
        'anchor': annotation.anchor,
        'text': annotation.text,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<String?> savedLessonReading(String date) async {
    final rows = await (await database).query(
      'lesson_readings',
      columns: ['content'],
      where: 'date=?',
      whereArgs: [date],
    );
    return rows.firstOrNull?['content'] as String?;
  }

  Future<List<({DateTime date, String title})>> archivedLessonReadings() async {
    final rows = await (await database).query(
      'lesson_readings',
      columns: ['date', 'title'],
      orderBy: 'date DESC',
    );
    return [
      for (final row in rows)
        (
          date: DateTime.parse(row['date'] as String),
          title: row['title'] as String,
        ),
    ];
  }

  Future<void> saveLessonReading(
    String date,
    String title,
    String content,
  ) async {
    await (await database).insert('lesson_readings', {
      'date': date,
      'title': title,
      'content': content,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<JournalFolder>> folders() async => (await (await database).query(
    'folders',
    orderBy: 'name COLLATE NOCASE',
  )).map(JournalFolder.row).toList();

  Future<void> createFolder(String name, {int? parentId}) async {
    await (await database).insert('folders', {
      'name': _folderName(name),
      'parent_id': parentId,
    });
  }

  Future<void> renameFolder(int id, String name) async {
    await (await database).update(
      'folders',
      {'name': _folderName(name)},
      where: 'id=?',
      whereArgs: [id],
    );
  }

  String _folderName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Enter a folder name.');
    return trimmed;
  }

  Future<void> moveDocument(String id, int? folderId) async {
    await (await database).update(
      'documents',
      {'folder_id': folderId},
      where: 'id=?',
      whereArgs: [id],
    );
  }

  Future<List<JournalDocument>> list({String? contextKey}) async {
    final db = await database;
    final rows = contextKey == null
        ? await db.query(
            'documents',
            where: 'trashed_at IS NULL',
            orderBy: 'pinned DESC, updated DESC',
          )
        : await db.rawQuery(
            'SELECT d.* FROM documents d JOIN contexts c ON c.document_id=d.id WHERE c.context_key=? AND d.trashed_at IS NULL ORDER BY d.pinned DESC, d.updated DESC',
            [contextKey],
          );
    return rows.map(JournalDocument.row).toList();
  }

  Future<void> setPinned(String id, bool pinned) async {
    await (await database).update(
      'documents',
      {'pinned': pinned ? 1 : 0},
      where: 'id=?',
      whereArgs: [id],
    );
  }

  Future<Set<String>> activeStudyLocations(String prefix) async {
    final rows = await (await database).rawQuery(
      'SELECT DISTINCT c.context_key FROM contexts c '
      'JOIN documents d ON d.id = c.document_id '
      'WHERE d.trashed_at IS NULL AND substr(c.context_key, 1, ?) = ?',
      [prefix.length, prefix],
    );
    return {for (final row in rows) row['context_key'] as String};
  }

  Future<List<JournalDocument>> listTrash() async {
    final rows = await (await database).query(
      'documents',
      where: 'trashed_at IS NOT NULL',
      orderBy: 'trashed_at DESC, id DESC',
    );
    return rows.map(JournalDocument.row).toList();
  }

  Future<void> moveToTrash(String id) async {
    await _markTrashed(await database, id);
    studyLocationsChanged.value++;
  }

  Future<JournalDocument> trashOpenNote(JournalDocument note) async {
    final replacement = await (await database).transaction((txn) async {
      await _markTrashed(txn, note.id);
      final remaining = await txn.rawQuery(
        'SELECT * FROM documents WHERE trashed_at IS NULL '
        'ORDER BY (folder_id IS ?) DESC, updated DESC LIMIT 1',
        [note.folderId],
      );
      if (remaining.isNotEmpty) return JournalDocument.row(remaining.single);
      final blank = await _insertDocument(txn, folderId: note.folderId);
      return JournalDocument.row(blank);
    });
    studyLocationsChanged.value++;
    return replacement;
  }

  Future<void> _markTrashed(DatabaseExecutor db, String id) async {
    await db.update(
      'documents',
      {'trashed_at': _now().millisecondsSinceEpoch},
      where: 'id=? AND trashed_at IS NULL',
      whereArgs: [id],
    );
  }

  Future<void> restoreFromTrash(String id) async {
    await (await database).update(
      'documents',
      {'trashed_at': null},
      where: 'id=? AND trashed_at IS NOT NULL',
      whereArgs: [id],
    );
    studyLocationsChanged.value++;
  }

  Future<JournalDocument> get(String id) async => JournalDocument.row(
    (await (await database).query(
      'documents',
      where: 'id=?',
      whereArgs: [id],
    )).single,
  );
  Future<JournalDocument> create({
    String title = 'Untitled note',
    JournalContext? context,
    int? folderId,
    String html = '<p><br></p>',
    String position = '{}',
    List<JournalContext> links = const [],
    List<JournalLessonAnnotation> annotations = const [],
    String? wordOriginal,
    String? originalSnapshot,
    JournalPageSetup pageSetup = const JournalPageSetup(),
  }) async {
    final document = await (await database).transaction((txn) async {
      final row = await _insertDocument(
        txn,
        title: title,
        html: html,
        position: position,
        folderId: folderId,
        pageSetup: pageSetup,
      );
      final id = row['id'] as String;
      if (wordOriginal != null) {
        await txn.update(
          'documents',
          {
            'word_original': wordOriginal,
            'saved_file_snapshot': originalSnapshot,
          },
          where: 'id=?',
          whereArgs: [id],
        );
        if (originalSnapshot != null) {
          await _recordWordVersion(
            txn,
            id,
            title,
            html,
            'Opened original',
            originalSnapshot,
          );
        }
      }
      if (context != null) await _link(txn, id, context);
      for (final link in links) {
        await _link(txn, id, link);
      }
      for (final annotation in annotations) {
        await _writeLessonAnnotation(txn, id, annotation);
      }
      return JournalDocument.row(row);
    });
    if (context?.isStudyLocation == true ||
        links.any((link) => link.isStudyLocation)) {
      studyLocationsChanged.value++;
    }
    return document;
  }

  Future<Map<String, Object?>> _insertDocument(
    DatabaseExecutor db, {
    String title = 'Untitled note',
    String html = '<p><br></p>',
    String position = '{}',
    int? folderId,
    JournalPageSetup pageSetup = const JournalPageSetup(),
  }) => insertJournalDocument(
    db,
    now: _now(),
    position: JournalDocument.decodePosition(position),
    title: title,
    html: html,
    folderId: folderId,
    pageSetup: pageSetup,
  );

  Future<void> _link(DatabaseExecutor db, String id, JournalContext context) =>
      db
          .insert('contexts', {
            'document_id': id,
            'context_key': context.key,
            'label': context.label,
            'uri': context.uri,
          }, conflictAlgorithm: ConflictAlgorithm.replace)
          .then((_) {});
  Future<void> link(String id, JournalContext context) async {
    await _link(await database, id, context);
    if (context.isStudyLocation) studyLocationsChanged.value++;
  }

  Future<void> unlink(String id, String contextKey) async {
    await (await database).delete(
      'contexts',
      where: 'document_id=? AND context_key=?',
      whereArgs: [id, contextKey],
    );
    if (JournalContext(contextKey, '').isStudyLocation) {
      studyLocationsChanged.value++;
    }
  }

  Future<List<JournalContext>> contexts(String id) async =>
      (await (await database).query(
            'contexts',
            where: 'document_id=?',
            whereArgs: [id],
          ))
          .map(
            (r) => JournalContext(
              r['context_key'] as String,
              r['label'] as String,
              uri: r['uri'] as String,
            ),
          )
          .toList();
  Future<JournalDocument> save(
    JournalDocument previous, {
    required String title,
    required String html,
    required String position,
    List<JournalContext>? restoreLinks,
    List<JournalLessonAnnotation>? restoreAnnotations,
    JournalPageSetup? pageSetup,
    int? conflictDraftId,
  }) async {
    final db = await database;
    int? conflict;
    position = jsonEncode({
      ...JournalDocument.decodePosition(position),
      'independentHeading': true,
    });
    final setup = pageSetup ?? previous.pageSetup;
    int? folderId;
    final now = _now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final row = (await txn.query(
        'documents',
        where: 'id=?',
        whereArgs: [previous.id],
      )).single;
      folderId = row['folder_id'] as int?;
      if (row['revision'] != previous.revision) {
        conflict = await writeJournalConflictDraft(
          txn,
          documentId: previous.id,
          draftId: conflictDraftId,
          title: title, html: html,
          pageSetup: _encodePageSetup(setup),
          saved: now,
        );
        await _pruneHistory(txn, documentId: previous.id); // Count/age bound.
        return;
      }
      final oldSetup = JournalDocument.pageSetupFromRow(row);
      final layoutChanged = oldSetup != setup;
      final previousBody = JournalDocument.row(row).html;
      if (previousBody != html || row['title'] != title || layoutChanged) {
        final recent = await txn.query(
          'recovery',
          where: 'document_id=? AND reason=?',
          whereArgs: [previous.id, 'Autosave'],
          orderBy: 'saved DESC',
          limit: 1,
        );
        if (layoutChanged ||
            recent.isEmpty ||
            now - (recent.first['saved'] as int) > 30000) {
          await _recordWordVersion(
            txn,
            previous.id,
            row['title'] as String,
            previousBody,
            'Autosave',
            null,
            pageSetup: oldSetup,
          );
        }
      }
      await txn.update(
        'documents',
        {
          'title': title,
          'html': html,
          'position': position,
          'page_setup': _encodePageSetup(setup),
          'revision': previous.revision + 1,
          'updated': now,
        },
        where: 'id=?',
        whereArgs: [previous.id],
      );
      if (restoreLinks != null) {
        await txn.delete(
          'contexts',
          where: 'document_id=?',
          whereArgs: [previous.id],
        );
        for (final link in restoreLinks) {
          await _link(txn, previous.id, link);
        }
      }
      if (restoreAnnotations != null) {
        await txn.delete(
          'lesson_annotations',
          where: 'document_id=?',
          whereArgs: [previous.id],
        );
        for (final annotation in restoreAnnotations) {
          await _writeLessonAnnotation(txn, previous.id, annotation);
        }
      }
    });
    if (conflict != null) throw JournalConflict(draftId: conflict);
    if (restoreLinks != null) studyLocationsChanged.value++;
    return JournalDocument(
      id: previous.id,
      title: title,
      html: html,
      position: position,
      originalFileName: previous.originalFileName,
      originalFilePath: previous.originalFilePath,
      revision: previous.revision + 1,
      updated: now,
      folderId: folderId,
      pageSetup: setup,
    );
  }

  Future<void> checkpoint(JournalDocument document, {String? snapshot}) async {
    await (await database).transaction(
      (txn) => _recordWordVersion(
        txn,
        document.id,
        document.title,
        document.html,
        'Before recovery',
        snapshot,
        pageSetup: document.pageSetup,
      ),
    );
  }

  Future<List<Map<String, Object?>>> recovery(String id) async =>
      (await database).transaction((txn) async {
        await _pruneHistory(txn, documentId: id);
        return txn.query(
          'recovery',
          where: 'document_id=?',
          whereArgs: [id],
          orderBy: 'id DESC',
          limit: maxHistoryVersions,
        );
      });
  Future<Map<String, dynamic>> layout() async => _readLayout(await database);

  Future<Map<String, dynamic>> _readLayout(DatabaseExecutor db) async {
    final rows = await db.query(
      'layout',
      where: 'key=?',
      whereArgs: ['workspace'],
    );
    return rows.isEmpty
        ? {}
        : jsonDecode(rows.single['value'] as String) as Map<String, dynamic>;
  }

  Future<void> saveLayout(Map<String, Object?> value) async {
    await (await database).transaction((txn) async {
      final layout = await _readLayout(txn);
      await txn.insert('layout', {
        'key': 'workspace',
        'value': jsonEncode({...layout, ...value}),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }
}
