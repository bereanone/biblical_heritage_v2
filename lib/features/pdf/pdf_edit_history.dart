import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Immutable PDF revisions give undo/redo and crash recovery without ever
/// writing into the user's source file. Only this owned draft directory is pruned.
class PdfEditHistory {
  PdfEditHistory._(
    this.directory,
    this.sourceHash,
    this.revisions,
    this.cursor,
    this.savedRevision,
    this.nextRevision,
  );
  final Directory directory;
  final String sourceHash;
  final List<int> revisions;
  int cursor, savedRevision, nextRevision;
  bool get dirty => revisions[cursor] != savedRevision;
  bool get canUndo => cursor > 0;
  bool get canRedo => cursor + 1 < revisions.length;
  File get current =>
      File('${directory.path}/revision-${revisions[cursor]}.pdf');

  static Future<PdfEditHistory> open(
    File source,
    Directory root,
    String identity,
  ) async {
    final bytes = await source.readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final key = sha256.convert(utf8.encode('$identity:$digest')).toString();
    final directory = Directory('${root.path}/$key');
    await directory.create(recursive: true);
    final manifest = File('${directory.path}/history.json');
    if (await manifest.exists()) {
      final restored = await _readDraft(directory, digest);
      if (restored != null) return restored;
      final fresh = Directory(
        '${directory.path}-recovered-${DateTime.now().microsecondsSinceEpoch}',
      );
      await fresh.create();
      return _create(bytes, fresh, digest);
    }
    return _create(bytes, directory, digest);
  }

  /// Restore an existing workspace before displaying either Read or Edit.
  /// Opening a PDF for reading never creates a draft or changes the source.
  static Future<PdfEditHistory?> restoreExisting(
    File source,
    Directory root,
    String identity,
  ) async {
    if (!await root.exists()) return null;
    final digest = sha256.convert(await source.readAsBytes()).toString();
    final key = sha256.convert(utf8.encode('$identity:$digest')).toString();
    return _readDraft(Directory('${root.path}/$key'), digest);
  }

  static Future<PdfEditHistory?> _readDraft(
    Directory directory,
    String digest,
  ) async {
    final manifest = File('${directory.path}/history.json');
    if (!await manifest.exists()) return null;
    try {
      final data =
          jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
      final revisions = (data['revisions'] as List).cast<int>();
      final cursor = data['cursor'] as int,
          saved = data['saved'] as int,
          next = data['next'] as int;
      if (data['sourceHash'] == digest &&
          revisions.isNotEmpty &&
          revisions.length <= 26 &&
          cursor >= 0 &&
          cursor < revisions.length &&
          revisions.every((r) => r >= 0 && r < next)) {
        final result = PdfEditHistory._(
          directory,
          digest,
          revisions,
          cursor,
          saved,
          next,
        );
        if (await result.current.exists()) return result;
      }
    } catch (_) {
      /* Leave an incomplete draft intact and use a fresh subfolder. */
    }
    return null;
  }

  static Future<PdfEditHistory> _create(
    Uint8List bytes,
    Directory directory,
    String digest,
  ) async {
    final history = PdfEditHistory._(directory, digest, [0], 0, 0, 1);
    await history.current.writeAsBytes(bytes, flush: true);
    await history._persist();
    return history;
  }

  Future<void> commit(Uint8List bytes) async {
    if (bytes.length < 5 || utf8.decode(bytes.take(5).toList()) != '%PDF-') {
      throw const FormatException('Could not save a valid PDF revision.');
    }
    final revision = nextRevision;
    await File(
      '${directory.path}/revision-$revision.pdf',
    ).writeAsBytes(bytes, flush: true);
    final updated = revisions.take(cursor + 1).toList()..add(revision);
    if (updated.length > 25) updated.removeAt(1);
    final newCursor = updated.length - 1;
    await _writeState(updated, newCursor, savedRevision, revision + 1);
    revisions
      ..clear()
      ..addAll(updated);
    cursor = newCursor;
    nextRevision = revision + 1;
    // The new state is committed; cleanup failure must not undo a successful edit.
    await _prune().catchError((Object _) {});
  }

  Future<void> undo() async {
    if (canUndo) {
      await _writeState(revisions, cursor - 1, savedRevision, nextRevision);
      cursor--;
    }
  }

  Future<void> redo() async {
    if (canRedo) {
      await _writeState(revisions, cursor + 1, savedRevision, nextRevision);
      cursor++;
    }
  }

  Future<void> markSaved() async {
    savedRevision = revisions[cursor];
    await _persist();
  }

  Future<void> discard() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<void> _persist() =>
      _writeState(revisions, cursor, savedRevision, nextRevision);
  Future<void> _writeState(
    List<int> entries,
    int selected,
    int saved,
    int next,
  ) async {
    final pending = File('${directory.path}/history.next');
    await pending.writeAsString(
      jsonEncode({
        'sourceHash': sourceHash,
        'revisions': entries,
        'cursor': selected,
        'saved': saved,
        'next': next,
      }),
      flush: true,
    );
    await pending.rename('${directory.path}/history.json');
  }

  Future<void> _prune() async {
    final keep = revisions.map((r) => 'revision-$r.pdf').toSet();
    await for (final entry in directory.list()) {
      if (entry is File &&
          RegExp(r'/revision-\d+\.pdf$').hasMatch(entry.path) &&
          !keep.contains(entry.uri.pathSegments.last)) {
        await entry.delete();
      }
    }
  }
}
