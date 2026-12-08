import 'package:flutter/foundation.dart';

import '../data/journal_page_setup.dart';

/// How one Journal write ended.
enum JournalSaveOutcome {
  /// The note itself now holds the editor's text.
  saved,

  /// The note changed elsewhere; the text is durable as a Conflicting draft.
  draftKept,

  /// Nothing durable was written; the latest text exists only in the editor.
  failed,
}

/// Coordinates Journal autosaves with bounded pending work.
///
/// At most one write runs and at most one waits. A waiting write reads the
/// editor's newest text when it starts, so further requests made while it waits
/// add nothing: there is never a queued full-document copy per keystroke.
/// A changed page setup is held as one resolved value (not a chain of
/// transforms) until the note itself is saved, so conflicting text saves keep
/// it. [latestIsDurable] says whether the newest requested edit reached disk.
class JournalSaveQueue {
  Future<void> _tail = Future.value();
  bool _waiting = false;
  int _requested = 0, _durable = 0;
  JournalPageSetup? _setup;

  /// Completes once every requested write has finished.
  Future<void> get idle => _tail;

  /// 0 or 1: the number of writes waiting behind the running one.
  int get waitingWrites => _waiting ? 1 : 0;

  /// The page setup still to be written to the note, if it changed.
  JournalPageSetup? get pendingSetup => _setup;

  /// True when the newest requested edit is on disk, in the note or a draft.
  bool get latestIsDurable => _durable == _requested;

  void changeSetup(
    JournalPageSetup current, {
    JournalPageSetup? to,
    JournalPageSetup Function(JournalPageSetup)? update,
  }) => _setup = to ?? update!(_setup ?? current);

  /// Forgets pending state when the editor switches to another note.
  void reset() {
    _setup = null;
    _durable = _requested;
  }

  void request(Future<JournalSaveOutcome> Function(JournalPageSetup?) write) {
    _requested++;
    if (_waiting) return;
    _waiting = true;
    _tail = _tail.then((_) async {
      _waiting = false;
      final edit = _requested, setup = _setup;
      var outcome = JournalSaveOutcome.failed;
      try {
        outcome = await write(setup);
      } catch (error) {
        debugPrint('Journal save failed: $error');
      }
      if (outcome == JournalSaveOutcome.failed) return;
      if (_durable < edit) _durable = edit;
      if (outcome == JournalSaveOutcome.saved && identical(_setup, setup)) {
        _setup = null;
      }
    });
  }
}
