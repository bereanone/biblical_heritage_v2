import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/bootstrap/sandbox_bootstrap.dart';
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_document_export.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_file_locations.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/data/journal_page_setup.dart';
import 'package:studybible2/features/journal/presentation/journal_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late JournalRepository repo;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('journal-test-');
    repo = JournalRepository(databasePath: '${directory.path}/journal.sqlite');
  });
  tearDown(() async {
    await (await repo.database).close();
    await directory.delete(recursive: true);
  });

  test(
    'a legacy displayed heading becomes independent and can be removed',
    () async {
      final note = await repo.create(
        title: 'Original & name',
        html: '<p>Body</p>',
      );
      final db = await repo.database;
      await db.update(
        'documents',
        {'position': '{"version":2,"from":2,"to":2}'},
        where: 'id=?',
        whereArgs: [note.id],
      );
      final legacy = await repo.get(note.id);
      expect(legacy.html, '<h1>Original &amp; name</h1><p>Body</p>');
      final renamed = await repo.save(
        legacy,
        title: 'New name',
        html: legacy.html,
        position: legacy.position,
      );
      expect((await repo.get(note.id)).html, legacy.html);
      await repo.save(
        renamed,
        title: 'New name',
        html: '<p>Body</p>',
        position: '{}',
      );
      expect((await repo.get(note.id)).html, '<p>Body</p>');
    },
  );

  test(
    'page setup survives reopen and an autosave records the old setup',
    () async {
      const landscape = JournalPageSetup(
        paper: JournalPaper.a4,
        landscape: true,
      );
      const narrow = JournalPageSetup(margins: JournalMargins.narrow);
      final note = await repo.create(title: 'Study', pageSetup: landscape);
      final saved = await repo.save(
        note,
        title: note.title,
        html: note.html,
        position: '{}',
        pageSetup: narrow,
      );
      await repo.save(
        saved,
        title: saved.title,
        html: '<p>Edited</p>',
        position: '{}',
      );
      await (await repo.database).close();
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect((await repo.get(note.id)).pageSetup, narrow);
      expect(
        JournalDocument.pageSetupFromRow((await repo.recovery(note.id)).last),
        landscape,
      );
      expect((await repo.create()).pageSetup.isDefault, isTrue);
    },
  );

  test(
    'history expires after 90 days without removing the current document',
    () async {
      await (await repo.database).close();
      var now = DateTime.utc(2026, 1, 1);
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
        clock: () => now,
      );
      final note = await repo.create(
        title: 'Keep me',
        html: '<p>Current</p>',
        wordOriginal: 'original bookmark',
        originalSnapshot: const JournalDocumentFile(
          title: 'Keep me',
          html: '<p>Current</p>',
          links: [],
          annotations: [],
        ).encode(),
      );
      final original = await repo.savedFile(note.id);
      final link = JournalContext.lesson(DateTime(2026, 1, 1));
      await repo.link(note.id, link);
      await repo.checkpoint(note, snapshot: 'old snapshot');
      now = now.add(const Duration(days: 89));
      expect(await repo.recovery(note.id), hasLength(2));
      await repo.checkpoint(note, snapshot: 'recent snapshot');
      now = now.add(const Duration(days: 2));
      await (await repo.database).close();
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
        clock: () => now,
      );
      final db = await repo.database;
      expect(
        (await db.query('recovery')).single['document_snapshot'],
        'recent snapshot',
      );
      expect((await repo.get(note.id)).html, '<p>Current</p>');
      expect(await repo.wordOriginal(note.id), 'original bookmark');
      expect(await repo.savedFile(note.id), original);
      expect(original?.snapshot, contains('<p>Current</p>'));
      expect((await repo.contexts(note.id)).single.key, link.key);
    },
  );

  test(
    'history storage is capped and unchanged saves do not duplicate snapshots',
    () async {
      final note = await repo.create(title: 'Study', html: '<p>Keep</p>');
      for (var i = 0; i < 105; i++) {
        await repo.checkpoint(note, snapshot: 'version $i');
      }
      final db = await repo.database;
      expect(await db.query('recovery'), hasLength(100));
      expect(
        (await repo.recovery(note.id)).first['document_snapshot'],
        'version 104',
      );
      await repo.recordWordSave(
        note,
        original: 'same source',
        snapshot: 'same content',
      );
      final latest = (await repo.recovery(note.id)).first['id'];
      await repo.recordWordSave(
        note,
        original: 'same source',
        snapshot: 'same content',
      );
      expect((await repo.recovery(note.id)).first['id'], latest);
      expect((await repo.savedFile(note.id))?.snapshot, 'same content');
      expect(await db.query('recovery'), hasLength(100));
      expect((await repo.get(note.id)).html, '<p>Keep</p>');
    },
  );

  test(
    'a saved receipt survives restart and reconnect preserves history',
    () async {
      final note = await repo.create(title: 'Study', html: '<p>Study</p>');
      const receipt =
          '{"needsSelection":true,"name":"Study.pdf","fingerprint":"digest"}';
      const linked =
          '{"bookmark":"grant","name":"Study.pdf","fingerprint":"digest"}';
      await repo.recordWordSave(note, original: receipt, snapshot: 'saved');
      final versions = await repo.recovery(note.id);
      await (await repo.database).close();
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect(await repo.wordOriginal(note.id), receipt);
      expect(await repo.reconnectSavedFile(note.id, receipt, linked), isTrue);
      expect(await repo.reconnectSavedFile(note.id, receipt, 'stale'), isFalse);
      expect(await repo.wordOriginal(note.id), linked);
      expect(await repo.recovery(note.id), versions);
    },
  );

  test(
    'Word save keeps its source and restorable saved version across reopen',
    () async {
      const original = '{"bookmark":"before","name":"Study.docx"}';
      const updated = '{"bookmark":"after","name":"Study.docx"}';
      final day = DateTime(2026, 11, 17);
      final link = JournalContext.lesson(day);
      final answer = JournalLessonAnnotation(
        date: day,
        block: 1,
        kind: JournalAnnotationKind.answer,
        anchor: 'Question',
        text: 'My first answer',
      );
      final opened = JournalDocumentFile(
        title: 'Study',
        html: '<p>Original</p>',
        links: [link],
        annotations: [answer],
      );
      final note = await repo.create(
        title: opened.title,
        html: opened.html,
        links: opened.links,
        annotations: opened.annotations,
        wordOriginal: original,
        originalSnapshot: opened.encode(),
      );
      expect(await repo.wordOriginal(note.id), original);
      final edited = await repo.save(
        note,
        title: 'Study',
        html: '<p>New Word content</p>',
        position: '{}',
      );
      await repo.recordWordSave(
        edited,
        original: updated,
        snapshot: const JournalDocumentFile(
          title: 'Study',
          html: '<p>New Word content</p>',
          links: [],
          annotations: [],
        ).encode(),
      );
      await (await repo.database).close();
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect(await repo.wordOriginal(note.id), updated);
      final versions = await repo.recovery(note.id);
      expect(versions.first['reason'], 'Saved to original');
      final baseline = versions.singleWhere(
        (row) => row['reason'] == 'Opened original',
      );
      final restored = JournalDocumentFile.decode(
        baseline['document_snapshot'] as String,
      );
      final result = await repo.save(
        await repo.get(note.id),
        title: restored.title,
        html: restored.html,
        position: '{}',
        restoreLinks: restored.links,
        restoreAnnotations: restored.annotations,
      );
      expect(result.html, opened.html);
      expect((await repo.contexts(note.id)).single.key, link.key);
      expect((await repo.lessonAnnotations(note.id)).single.text, answer.text);
      expect(
        await repo.wordOriginal(note.id),
        updated,
        reason: 'Restoring locally must not change the external save baseline.',
      );
    },
  );

  test(
    'existing journals gain version storage without changing notes',
    () async {
      final note = await repo.create(
        title: 'Existing note',
        html: '<p>Preserved</p>',
      );
      final db = await repo.database;
      await db.execute('ALTER TABLE documents DROP COLUMN pinned');
      await db.execute('ALTER TABLE documents DROP COLUMN page_setup');
      await db.execute('ALTER TABLE recovery DROP COLUMN page_setup');
      await db.execute('ALTER TABLE documents DROP COLUMN saved_file_snapshot');
      await db.execute('ALTER TABLE documents DROP COLUMN word_original');
      await db.execute('ALTER TABLE recovery DROP COLUMN document_snapshot');
      await db.execute('DROP TABLE image_library');
      await db.setVersion(4);
      await db.close();
      repo = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      expect((await repo.get(note.id)).html, '<p>Preserved</p>');
      expect(await repo.wordOriginal(note.id), isNull);
      await repo.checkpoint(note, snapshot: 'new version');
      expect(
        (await repo.recovery(note.id)).single['document_snapshot'],
        'new version',
      );
    },
  );

  test('migration uses the last file save as the close baseline', () async {
    const original = '{"bookmark":"before","name":"Study.docx"}';
    const opened = JournalDocumentFile(
      title: 'Study',
      html: '<p>Original</p>',
      links: [],
      annotations: [],
    );
    final note = await repo.create(
      title: opened.title,
      html: opened.html,
      wordOriginal: original,
      originalSnapshot: opened.encode(),
    );
    const saved = JournalDocumentFile(
      title: 'Study',
      html: '<p><strong>Saved</strong></p>',
      links: [],
      annotations: [],
    );
    await repo.recordWordSave(
      note,
      original: original,
      snapshot: saved.encode(),
    );
    final draft = await repo.save(
      note,
      title: 'Study',
      html: '<p>Unsaved draft</p>',
      position: '{}',
    );
    await repo.checkpoint(draft, snapshot: 'draft snapshot');
    final db = await repo.database;
    await db.execute('ALTER TABLE documents DROP COLUMN pinned');
    await db.execute('ALTER TABLE documents DROP COLUMN page_setup');
    await db.execute('ALTER TABLE recovery DROP COLUMN page_setup');
    await db.execute('ALTER TABLE documents DROP COLUMN saved_file_snapshot');
    await db.execute('DROP TABLE image_library');
    await db.setVersion(5);
    await db.close();
    repo = JournalRepository(databasePath: '${directory.path}/journal.sqlite');
    expect(await repo.savedFile(note.id), (
      reference: original,
      snapshot: saved.encode(),
    ));
    expect((await repo.get(note.id)).html, draft.html);
  });

  test(
    'Save As uses the chosen format without duplicate filename extensions',
    () {
      expect(
        journalExportFileName('My study.docx', extension: 'docx'),
        'My study.docx',
      );
      expect(
        journalExportFileName('My study.DOCX', extension: 'pdf'),
        'My study.pdf',
      );
      expect(
        journalExportFileName('My study.pdf', extension: 'docx'),
        'My study.docx',
      );
      expect(
        journalExportFileName('  My study  ', extension: 'pdf'),
        'My study.pdf',
      );
      expect(journalExportFileName('   ', extension: 'docx'), 'Journal.docx');
      expect(journalExportFileName('CON.docx', extension: 'docx'), '_CON.docx');
    },
  );

  test('Word export keeps editable text, formatting and links', () async {
    const markup = '''
      <h1>Journal study</h1>
      <p><span style="font-family: Georgia; font-size: 15pt">εὐαγγελίζω</span>
      <strong>Good news</strong> <a href="https://example.org">Reference</a></p>
      <p>רֵאשִׁית</p>
      ''';
    final bytes = await JournalExportFormat.word.render(markup, title: 'Study');
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = archive.findFile('word/document.xml')!.content;
    final xmlText = utf8.decode(document);
    final relationships = archive.findFile('word/_rels/document.xml.rels')!;
    expect(xmlText, contains('Good news'));
    expect(xmlText, contains('Georgia'));
    expect(xmlText, contains('εὐαγγελίζω'));
    expect(xmlText, contains('רֵאשִׁית'));
    expect(xmlText, contains('<w:b'));
    expect(xmlText, contains('<w:hyperlink'));
    expect(utf8.decode(relationships.content), contains('https://example.org'));
  });

  test('export format starts at PDF and remembers the latest save', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await JournalExportFormat.lastUsed(), JournalExportFormat.pdf);
    await JournalExportFormat.word.remember();
    expect(await JournalExportFormat.lastUsed(), JournalExportFormat.word);
    await JournalExportFormat.pdf.remember();
    expect(await JournalExportFormat.lastUsed(), JournalExportFormat.pdf);
  });
  test(
    'a fixed save format stays in effect after a different export',
    () async {
      SharedPreferences.setMockInitialValues({});
      await JournalExportFormat.pdf.remember();
      await JournalSavePreference.word.save();
      expect(await JournalSavePreference.load(), JournalSavePreference.word);
      expect(
        await JournalSavePreference.defaultFormat(),
        JournalExportFormat.word,
      );
      await JournalSavePreference.pdf.save();
      await JournalExportFormat.word.remember();
      expect(
        await JournalSavePreference.defaultFormat(),
        JournalExportFormat.pdf,
      );
      await JournalSavePreference.lastUsed.save();
      expect(
        await JournalSavePreference.defaultFormat(),
        JournalExportFormat.word,
      );
    },
  );
  test('drop cap and custom spacing survive Journal and Word export', () async {
    const file = JournalDocumentFile(
      title: 'Formatted note',
      html:
          '<p data-journal-drop-cap="2" data-journal-drop-cap-font="Explora" style="line-height:1.85">“Álpha and '
          '<a href="https://example.org">a link</a>.”</p>',
      links: [],
      annotations: [],
    );
    final restored = JournalDocumentFile.decode(file.encode());
    expect(restored.html, contains('data-journal-drop-cap="2"'));
    expect(restored.html, contains('data-journal-drop-cap-font="Explora"'));
    expect(journalNeedsWebLayout(restored.html), isTrue);
    expect(journalNeedsWebLayout('<p>Plain paragraph</p>'), isFalse);
    final bytes = await JournalExportFormat.word.render(
      restored.html,
      title: restored.title,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xmlText = utf8.decode(archive.findFile('word/document.xml')!.content);
    expect(xmlText, contains('w:dropCap="drop"'));
    expect(xmlText, contains('w:lines="2"'));
    expect(xmlText, contains('“Á'));
    expect(xmlText, contains('lpha and '));
    expect(xmlText, contains('w:line="444"'));
    expect(xmlText, contains('<w:hyperlink'));
    expect(xmlText, contains('w:ascii="Explora"'));
    expect(
      archive.files.any((file) => file.name.startsWith('word/fonts/')),
      isTrue,
    );
  });
  test(
    'Almendra Display survives Journal, Word, and PDF font preparation',
    () async {
      const file = JournalDocumentFile(
        title: 'Almendra note',
        html:
            '<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">A</span>lpha begins.</p>',
        links: [],
        annotations: [],
      );
      final restored = JournalDocumentFile.decode(file.encode());
      expect(
        restored.html,
        contains('data-journal-drop-cap-font="Almendra Display"'),
      );
      expect(journalNeedsWebLayout(restored.html), isTrue);
      final bytes = await JournalExportFormat.word.render(
        restored.html,
        title: restored.title,
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      final xmlText = utf8.decode(
        archive.findFile('word/document.xml')!.content,
      );
      expect(xmlText, contains('w:ascii="Almendra Display"'));
      expect(
        archive.files.any((file) => file.name.startsWith('word/fonts/')),
        isTrue,
      );
    },
  );
  test('Word and editable Journal preserve the full selected drop cap', () async {
    const file = JournalDocumentFile(
      title: 'Selected drop cap',
      html:
          '<p>12 For I neither received it of man.</p>'
          '<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Explora">O<strong>ur</strong></span> interpretation of Scripture.</p>'
          '<p>A later <span data-journal-drop-cap-text="inline">word</span> stays in place.</p>',
      links: [],
      annotations: [],
    );
    final restored = JournalDocumentFile.decode(file.encode());
    expect(restored.html, file.html);
    expect(journalNeedsWebLayout(restored.html), isTrue);
    final bytes = await JournalExportFormat.word.render(
      restored.html,
      title: restored.title,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xmlText = utf8.decode(archive.findFile('word/document.xml')!.content);
    expect(RegExp('w:dropCap="drop"').allMatches(xmlText).length, 1);
    expect(xmlText, contains('>Our</w:t>'));
    expect(xmlText, contains('>12 For I neither received it of man.</w:t>'));
    expect(xmlText, contains('>word</w:t>'));
  });
  test('a saved cap after a blank line exports at its chosen size', () async {
    const source =
        '<p><br><span data-journal-drop-cap-text="inline">'
        '<span style="font-family:Explora;font-size:52pt">This</span></span>'
        ' is a note about the Sabbath Day.</p>';
    const note = JournalDocument(
      id: 'study',
      title: 'Study',
      html: source,
      revision: 0,
      updated: 0,
    );
    final rendered = journalDocumentHtml(note, const []);
    expect(rendered, contains('<br><span data-journal-drop-cap-text="start">'));
    expect(rendered, contains('font-size:52pt">This'));
    final bytes = await JournalExportFormat.word.render(source, title: 'Study');
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.content);
    expect(xml, contains('w:dropCap="drop"'));
    expect(xml, contains('w:lines="2"'));
    expect(xml, contains('w:sz w:val="104"'));
    expect(xml, contains('w:ascii="Explora"'));
    expect(xml, contains('>This</w:t>'));
  });
  test(
    'HTML and selection survive reopening; legacy data remains untouched',
    () async {
      final legacy = File('${directory.path}/user.db');
      await legacy.writeAsString('original user data');
      final note = await repo.create();
      const html =
          '<h2>Faith</h2><p><b>Hope</b> <a href="https://example.org/source">source</a></p>';
      await repo.save(
        note,
        title: 'Study',
        html: html,
        position: '{"start":4,"end":8,"scroll":250}',
      );
      final reopened = JournalRepository(
        databasePath: '${directory.path}/journal.sqlite',
      );
      final loaded = await reopened.get(note.id);
      expect(loaded.html, html);
      expect(loaded.position, contains('250'));
      expect(await legacy.readAsString(), 'original user data');
    },
  );
  test(
    'one note is linked to tags, Promises and quarterly contexts without copies',
    () async {
      final tag = JournalContext.tag('Faith');
      final lesson = JournalContext.lesson(DateTime(2026, 11, 12));
      final promise = JournalContext.promise(12, 'John 3:16');
      final note = await repo.create(context: tag);
      await repo.link(note.id, tag);
      await repo.link(note.id, lesson);
      await repo.link(note.id, promise);
      expect((await repo.list()).length, 1);
      expect((await repo.contexts(note.id)).length, 3);
      for (final key in [tag.key, lesson.key, promise.key]) {
        expect((await repo.list(contextKey: key)).single.id, note.id);
      }
    },
  );
  test(
    'stale writers cannot overwrite content and their draft is recoverable',
    () async {
      final note = await repo.create();
      await repo.save(
        note,
        title: 'First writer',
        html: '<p>Accepted</p>',
        position: '{}',
      );
      await expectLater(
        repo.save(
          note,
          title: 'Second writer',
          html: '<p>Preserve my draft</p>',
          position: '{}',
        ),
        throwsA(isA<JournalConflict>()),
      );
      expect((await repo.get(note.id)).html, '<p>Accepted</p>');
      final history = await repo.recovery(note.id);
      expect(history.first['html'], '<p>Preserve my draft</p>');
      expect(history.first['reason'], 'Conflicting draft');
    },
  );
  test(
    'recovery checkpoints preserve formatted content before restoration',
    () async {
      var note = await repo.create();
      note = await repo.save(
        note,
        title: 'First',
        html: '<p><i>Earlier</i></p>',
        position: '{}',
      );
      await repo.checkpoint(note);
      note = await repo.save(
        note,
        title: 'Second',
        html: '<p>Later</p>',
        position: '{}',
      );
      final old = (await repo.recovery(note.id)).first;
      await repo.checkpoint(note);
      await repo.save(
        note,
        title: old['title'] as String,
        html: old['html'] as String,
        position: '{}',
      );
      expect((await repo.get(note.id)).html, '<p><i>Earlier</i></p>');
      expect((await repo.recovery(note.id)).first['html'], '<p>Later</p>');
    },
  );
  test(
    'Trash restores a note to its folder with its lesson work and history',
    () async {
      final day = DateTime(2026, 11, 12);
      final lesson = JournalContext.lesson(day);
      await repo.createFolder('Study');
      final folder = (await repo.folders()).single;
      final note = await repo.create(
        title: 'Quarterly note',
        html: '<p>Offline study</p>',
        folderId: folder.id,
        context: lesson,
      );
      await repo.checkpoint(note);
      await repo.saveLessonAnnotation(
        note.id,
        JournalLessonAnnotation(
          date: day,
          block: 0,
          kind: JournalAnnotationKind.answer,
          anchor: 'Prompt',
          text: 'My answer',
        ),
      );
      await repo.moveToTrash(note.id);
      expect(await repo.list(), isEmpty);
      expect(await repo.list(contextKey: lesson.key), isEmpty);
      expect((await repo.listTrash()).single.id, note.id);
      final archive = ZipDecoder().decodeBytes(
        (await JournalFolderExport.prepare(repo)).toZip(),
      );
      expect(archive.files.where((entry) => entry.isFile), isEmpty);

      await repo.restoreFromTrash(note.id);
      expect(await repo.listTrash(), isEmpty);
      final restored = (await repo.list(contextKey: lesson.key)).single;
      expect(restored.html, note.html);
      expect(restored.folderId, folder.id);
      expect((await repo.lessonAnnotations(note.id)).single.text, 'My answer');
      expect((await repo.recovery(note.id)).single['html'], note.html);
    },
  );

  test('trashing the only open note leaves a usable editor', () async {
    final note = await repo.create(title: 'Completed study');
    final replacement = await repo.trashOpenNote(note);
    expect(replacement.id, isNot(note.id));
    expect((await repo.list()).single.id, replacement.id);
    expect((await repo.listTrash()).single.id, note.id);
    await repo.restoreFromTrash(note.id);
    final another = await repo.trashOpenNote(replacement);
    expect(another.id, note.id);
    expect((await repo.list()).single.id, note.id);
  });
  test(
    'opening a file remembers its folder until a new default is chosen',
    () async {
      SharedPreferences.setMockInitialValues({});
      final defaultFolder = await directory.createTemp('journal-default');
      final other = await directory.createTemp('journal-opened');
      await JournalFileLocations(
        folders: [defaultFolder.path],
        preferred: defaultFolder.path,
      ).save();
      expect(
        await JournalFileLocations.pickerDirectory(opening: true),
        defaultFolder.path,
      );

      await JournalFileLocations.rememberOpenedFile(
        File.fromUri(other.uri.resolve('study.journal.json')).path,
      );
      expect(
        await JournalFileLocations.pickerDirectory(opening: true),
        other.path,
      );
      expect(await JournalFileLocations.pickerDirectory(), defaultFolder.path);

      await JournalFileLocations(
        folders: [defaultFolder.path],
        preferred: defaultFolder.path,
      ).save();
      expect(
        await JournalFileLocations.pickerDirectory(opening: true),
        defaultFolder.path,
      );
    },
    skip: !JournalFileLocations.supportsFolderPresets,
  );
  test(
    'the last save folder becomes the next save default until a new default is chosen',
    () async {
      SharedPreferences.setMockInitialValues({});
      final defaultFolder = await directory.createTemp('journal-default');
      final savedTo = await directory.createTemp('journal-saved');
      await JournalFileLocations(
        folders: [defaultFolder.path],
        preferred: defaultFolder.path,
      ).save();
      expect(await JournalFileLocations.pickerDirectory(), defaultFolder.path);

      await JournalFileLocations.rememberSavedFile(
        File.fromUri(savedTo.uri.resolve('Timeline.docx')).path,
      );
      expect(await JournalFileLocations.pickerDirectory(), savedTo.path);
      // Opening a file elsewhere does not move the save default.
      await JournalFileLocations.rememberOpenedFile(
        File.fromUri(defaultFolder.uri.resolve('notes.docx')).path,
      );
      expect(await JournalFileLocations.pickerDirectory(), savedTo.path);

      await JournalFileLocations.rememberSavedDirectory(defaultFolder.path);
      await JournalFileLocations(
        folders: [defaultFolder.path],
        preferred: defaultFolder.path,
      ).save();
      expect(
        (await JournalFileLocations.load()).lastSavedDirectory,
        isNull,
        reason: 'choosing a default folder starts fresh',
      );
    },
    skip: !JournalFileLocations.supportsFolderPresets,
  );
  test('Journal layout is independently persisted', () async {
    await repo.saveLayout({'source': 1, 'fraction': .62, 'showSources': false});
    expect(await repo.layout(), {
      'source': 1,
      'fraction': .62,
      'showSources': false,
    });
  });
  test('Closing a document survives an independent lesson update', () async {
    final note = await repo.create(title: 'Keep this note');
    await repo.saveLayout({'document': note.id, 'paneMode': 'split'});
    await repo.saveLayout({'document': null});
    await repo.saveLayout({'lessonDay': '2026-11-16'});

    expect(await repo.layout(), {
      'document': null,
      'paneMode': 'split',
      'lessonDay': '2026-11-16',
    });
    expect((await repo.get(note.id)).title, 'Keep this note');
  });
  test('version 1 notes and links survive folder migration and export', () async {
    SandboxBootstrap.ensureSqfliteInitializedOnce();
    final v1 = await openDatabase(
      repo.databasePath!,
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE documents (id TEXT PRIMARY KEY, title TEXT NOT NULL, html TEXT NOT NULL, revision INTEGER NOT NULL, updated INTEGER NOT NULL, position TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE contexts (document_id TEXT NOT NULL REFERENCES documents(id), context_key TEXT NOT NULL, label TEXT NOT NULL, uri TEXT NOT NULL, PRIMARY KEY(document_id, context_key))',
        );
      },
    );
    final link = JournalContext.lesson(DateTime(2026, 11, 12));
    await v1.insert('documents', {
      'id': 'previous-note',
      'title': 'Daily / study',
      'html': '<p><strong>Prior note</strong></p>',
      'revision': 12,
      'updated': 1,
      'position': '{"scroll":389}',
    });
    await v1.insert('contexts', {
      'document_id': 'previous-note',
      'context_key': link.key,
      'label': link.label,
      'uri': link.uri,
    });
    await v1.close();

    final prior = await repo.get('previous-note');
    expect(prior.folderId, isNull);
    await repo.createFolder('Bible studies');
    final parent = (await repo.folders()).single;
    await repo.createFolder('Quarterly', parentId: parent.id);
    final child = (await repo.folders()).singleWhere(
      (folder) => folder.parentId == parent.id,
    );
    await repo.moveDocument(prior.id, child.id);
    await repo.create(title: 'daily _ study', folderId: child.id);
    final moved = (await repo.list(contextKey: link.key)).single;
    expect(moved.folderId, child.id);
    expect(moved.revision, 12);
    expect(moved.position, prior.position);
    expect(moved.html, prior.html);

    final export = await JournalFolderExport.prepare(repo);
    final output = await export.writeTo(directory);
    final nested = Directory('${output.path}/Bible studies/Quarterly');
    final notes = await nested
        .list()
        .where((entry) => entry is File)
        .cast<File>()
        .toList();
    expect(notes.length, 2);
    final contents = await Future.wait(
      notes.map((file) => file.readAsString()),
    );
    expect(contents.join(), contains(prior.html));
    expect(
      contents
          .expand((body) => html.parse(body).querySelectorAll('a'))
          .map((anchor) => anchor.attributes['href']),
      contains(link.uri),
    );
    final archive = ZipDecoder().decodeBytes(export.toZip());
    expect(
      archive.files.where((entry) => entry.isFile).map((entry) => entry.name),
      everyElement(startsWith('Journal/Bible studies/Quarterly/')),
    );

    await repo.unlink(prior.id, link.key);
    expect(await repo.list(contextKey: link.key), isEmpty);
    expect((await repo.get(prior.id)).html, prior.html);
  });
  test(
    'HTML editor payload cannot terminate its script with document contents',
    () async {
      final note = await repo.create(title: 'Test');
      final malicious = JournalDocument(
        id: note.id,
        title: note.title,
        html: '</script><script>alert(1)</script>',
        revision: 0,
        updated: 0,
      );
      final html = journalEditorHtml(malicious);
      expect(html, contains(r'\u003c/script>'));
      expect(html, isNot(contains('</script><script>alert(1)')));
      expect(html, contains('Content-Security-Policy'));
      expect(html, contains('window.JournalInitial'));
    },
  );
}
