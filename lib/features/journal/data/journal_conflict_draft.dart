import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const journalConflictDraftReason = 'Conflicting draft';

/// Keeps one working copy per unresolved Journal conflict.
///
/// The first stale save adds a 'Conflicting draft' version to the existing
/// Version History (the `recovery` table). Later edits and retries in the same
/// editing session update that row in place, so they never add rows or push
/// earlier versions out of the history limit. A separate conflict session
/// (no [draftId]) gets its own row, so independent drafts are both kept.
Future<int> writeJournalConflictDraft(
  DatabaseExecutor db, {
  required String documentId,
  required int? draftId,
  required String title,
  required String html,
  required String? pageSetup,
  required int saved,
}) async {
  final values = {
    'title': title,
    'html': html,
    'page_setup': pageSetup,
    'saved': saved,
  };
  if (draftId != null) {
    final updated = await db.update(
      'recovery',
      values,
      where: 'id=? AND document_id=? AND reason=?',
      whereArgs: [draftId, documentId, journalConflictDraftReason],
    );
    if (updated == 1) return draftId;
  }
  return db.insert('recovery', {
    ...values,
    'document_id': documentId,
    'reason': journalConflictDraftReason,
    'document_snapshot': null,
  });
}
