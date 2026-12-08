import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_page_setup.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_save_queue.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late String path;
  late JournalRepository repo;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('journal-conflict-');
    path = '${directory.path}/journal.sqlite';
    repo = JournalRepository(databasePath: path);
  });
  tearDown(() async {
    await (await repo.database).close();
    await directory.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> drafts(JournalRepository r, String id) async =>
      (await r.recovery(id))
          .where((row) => row['reason'] == 'Conflicting draft')
          .toList();

  /// Saves as the stale editor does; every attempt is a typed conflict.
  Future<int> staleSave(JournalDocument stale, String html, int? draftId) async {
    try {
      await repo.save(
        stale,
        title: 'Mine',
        html: html,
        position: '{}',
        conflictDraftId: draftId,
      );
    } on JournalConflict catch (conflict) {
      return conflict.draftId!;
    }
    fail('A stale save must not overwrite the other workspace.');
  }

  test('one working draft survives reopening while the saved version stays intact',
      () async {
    final stale = await repo.create();
    await repo.save(stale, title: 'Theirs', html: '<p>Theirs</p>', position: '{}');
    var draftId = await staleSave(stale, '<p>Mine 0</p>', null);
    for (var i = 1; i <= 25; i++) {
      // Rapid edits and retries after the conflict reuse the same draft row.
      expect(await staleSave(stale, '<p>Mine $i</p>', draftId), draftId);
    }
    await (await repo.database).close();
    repo = JournalRepository(databasePath: path);
    final kept = await drafts(repo, stale.id);
    expect(kept, hasLength(1));
    expect(kept.single['id'], draftId);
    expect(kept.single['html'], '<p>Mine 25</p>');
    expect((await repo.get(stale.id)).html, '<p>Theirs</p>');
  });

  test('earlier versions and independent conflicts are kept', () async {
    var note = await repo.create();
    note = await repo.save(note, title: 'v1', html: '<p>Intentional</p>', position: '{}');
    await repo.checkpoint(note);
    final stale = note;
    await repo.save(note, title: 'v2', html: '<p>Theirs</p>', position: '{}');
    final first = await staleSave(stale, '<p>Session one</p>', null);
    final second = await staleSave(stale, '<p>Session two</p>', null);
    expect(second, isNot(first));
    await staleSave(stale, '<p>Session one, later</p>', first);
    final history = await repo.recovery(note.id);
    expect(
      history.where((row) => row['reason'] == 'Before recovery').single['html'],
      '<p>Intentional</p>',
    );
    final byId = {for (final row in await drafts(repo, note.id)) row['id']: row['html']};
    expect(byId, {first: '<p>Session one, later</p>', second: '<p>Session two</p>'});
  });

  test('keeping the draft applies only over the reviewed version', () async {
    final stale = await repo.create();
    await repo.save(stale, title: 'Theirs', html: '<p>Theirs</p>', position: '{}');
    final draftId = await staleSave(stale, '<p>Mine</p>', null);
    final reviewed = await repo.get(stale.id);

    // The saved version changes again after review: a fresh review is required.
    await repo.save(reviewed, title: 'Theirs', html: '<p>Theirs, newer</p>', position: '{}');
    await repo.checkpoint(reviewed);
    await expectLater(
      repo.save(reviewed, title: 'Mine', html: '<p>Mine</p>', position: '{}'),
      throwsA(isA<JournalConflict>()),
    );
    expect((await repo.get(stale.id)).html, '<p>Theirs, newer</p>');

    final again = await repo.get(stale.id);
    await repo.checkpoint(again);
    await repo.save(again, title: 'Mine', html: '<p>Mine</p>', position: '{}');
    expect((await repo.get(stale.id)).html, '<p>Mine</p>');
    final history = await repo.recovery(stale.id);
    expect(history.map((row) => row['html']), contains('<p>Theirs, newer</p>'));
    expect(history.where((row) => row['id'] == draftId).single['html'], '<p>Mine</p>');
  });

  test('normal saves are unchanged and add no conflict drafts', () async {
    var note = await repo.create();
    for (var i = 0; i < 5; i++) {
      note = await repo.save(note, title: 'T', html: '<p>$i</p>', position: '{}');
    }
    expect(note.revision, 5);
    expect((await repo.get(note.id)).html, '<p>4</p>');
    expect(await drafts(repo, note.id), isEmpty);
  });

  test('a burst of edits keeps one pending write that reads the newest text',
      () async {
    final queue = JournalSaveQueue();
    final gate = Completer<void>();
    var latest = 0;
    final written = <int>[];
    Future<JournalSaveOutcome> write(JournalPageSetup? _) async {
      final value = latest;
      if (written.isEmpty) await gate.future;
      written.add(value);
      return JournalSaveOutcome.saved;
    }

    latest = 1;
    queue.request(write);
    await pumpEventQueue(); // The first write is now running, held at the gate.
    for (var i = 2; i <= 200; i++) {
      latest = i;
      queue.request(write);
      expect(queue.waitingWrites, lessThanOrEqualTo(1));
    }
    expect(queue.latestIsDurable, isFalse);
    gate.complete();
    await queue.idle;
    expect(written, [1, 200]);
    expect(queue.latestIsDurable, isTrue);
  });

  test('a failed write is reported as not durable and does not block later writes',
      () async {
    final queue = JournalSaveQueue();
    var attempts = 0;
    queue.request((_) async {
      attempts++;
      throw StateError('disk full');
    });
    await queue.idle;
    expect(queue.latestIsDurable, isFalse);
    queue.request((_) async {
      attempts++;
      return JournalSaveOutcome.failed;
    });
    await queue.idle;
    expect(queue.latestIsDurable, isFalse);
    queue.request((_) async {
      attempts++;
      return JournalSaveOutcome.saved;
    });
    await queue.idle;
    expect(attempts, 3);
    expect(queue.latestIsDurable, isTrue);
  });

  /// Mirrors the screen's write: real repository save, typed outcome.
  Future<JournalSaveOutcome> Function(JournalPageSetup?) editorWrite(
    JournalDocument Function() document,
    void Function(JournalDocument) saved,
    String Function() html,
    int? Function() draft,
    void Function(int) conflicted,
  ) => (setup) async {
    try {
      saved(await repo.save(
        document(),
        title: 'Mine',
        html: html(),
        position: '{}',
        pageSetup: setup,
        conflictDraftId: draft(),
      ));
      return JournalSaveOutcome.saved;
    } on JournalConflict catch (conflict) {
      conflicted(conflict.draftId!);
      return JournalSaveOutcome.draftKept;
    } catch (_) {
      return JournalSaveOutcome.failed;
    }
  };

  // Review Versions and Use Saved Version both replace the editor only after
  // `await idle` shows latestIsDurable (journal_screen.dart _keepsUnsavedWriting).
  test('editor replacement is refused until the latest writing is durable',
      () async {
    final stale = await repo.create();
    await repo.save(stale, title: 'Theirs', html: '<p>Theirs</p>', position: '{}');
    final queue = JournalSaveQueue();
    var html = '<p>Mine 1</p>';
    int? draftId;
    final write = editorWrite(() => stale, (_) {}, () => html, () => draftId,
        (id) => draftId = id);
    queue.request(write);
    await queue.idle;
    expect(queue.latestIsDurable, isTrue, reason: 'The draft row holds it.');

    // An edit arrives during the asynchronous resolution: not yet durable.
    final gate = Completer<void>();
    html = '<p>Mine 1b</p>';
    queue.request((setup) async {
      await gate.future;
      return write(setup);
    });
    expect(queue.latestIsDurable, isFalse);
    gate.complete();
    await queue.idle;
    expect(queue.latestIsDurable, isTrue);
    expect((await drafts(repo, stale.id)).single['html'], '<p>Mine 1b</p>');

    // Storage now fails: the newest edit must not count as saved.
    await (await repo.database).close();
    html = '<p>Mine 2, never written</p>';
    queue.request(write);
    await queue.idle;
    expect(queue.latestIsDurable, isFalse);

    repo = JournalRepository(databasePath: path);
    expect((await drafts(repo, stale.id)).single['html'], '<p>Mine 1b</p>');
  });

  test('a changed page setup survives conflicting text saves as one value',
      () async {
    const narrow = JournalPageSetup(margins: JournalMargins.narrow);
    const landscape = JournalPageSetup(paper: JournalPaper.a4, landscape: true);
    var current = await repo.create();
    final stale = current;
    await repo.save(current, title: 'Theirs', html: '<p>Theirs</p>', position: '{}');
    final queue = JournalSaveQueue();
    var html = '<p>Mine</p>';
    int? draftId;
    var document = stale;
    final write = editorWrite(() => document, (d) => document = d, () => html,
        () => draftId, (id) => draftId = id);
    queue.changeSetup(stale.pageSetup, to: narrow);
    queue.changeSetup(stale.pageSetup, update: (_) => landscape);
    queue.request(write);
    await queue.idle;
    for (var i = 0; i < 20; i++) {
      html = '<p>Mine $i</p>';
      queue.request(write);
      await queue.idle;
    }
    final kept = (await drafts(repo, stale.id)).single;
    expect(kept['html'], '<p>Mine 19</p>');
    expect(JournalDocument.pageSetupFromRow(kept), landscape);
    expect(queue.pendingSetup, landscape, reason: 'Held until the note saves.');

    // Once the editor saves to the note itself, the setup is written and cleared.
    current = await repo.get(stale.id);
    document = current;
    draftId = null;
    queue.request(write);
    await queue.idle;
    expect((await repo.get(stale.id)).pageSetup, landscape);
    expect(queue.pendingSetup, isNull);
  });

  test('independent conflict drafts stay within the history count and age bound',
      () async {
    var now = DateTime(2026, 1, 1);
    await (await repo.database).close();
    repo = JournalRepository(databasePath: path, clock: () => now);
    final stale = await repo.create();
    await repo.save(stale, title: 'Theirs', html: '<p>Theirs</p>', position: '{}');
    final old = await staleSave(stale, '<p>Old session</p>', null);
    now = now.add(JournalRepository.historyRetention + const Duration(days: 1));
    final ids = <int>[];
    for (var i = 0; i < JournalRepository.maxHistoryVersions + 5; i++) {
      ids.add(await staleSave(stale, '<p>Session $i</p>', null));
    }
    // Read the table directly: recovery() also prunes when it reads.
    final kept = await (await repo.database).query(
      'recovery',
      where: 'document_id=?',
      whereArgs: [stale.id],
      orderBy: 'id DESC',
    );
    expect(kept.length, lessThanOrEqualTo(JournalRepository.maxHistoryVersions));
    expect(kept.map((row) => row['id']), isNot(contains(old)));
    expect(kept.first['id'], ids.last);
    expect(kept.first['html'],
        '<p>Session ${JournalRepository.maxHistoryVersions + 4}</p>');
    expect((await repo.get(stale.id)).html, '<p>Theirs</p>');
  });
}
