import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_editor.dart';
import 'package:studybible2/features/journal/presentation/journal_webview.dart';

class _SnapshotController extends Fake implements WebViewController {
  _SnapshotController(this.result);
  final Future<Object> Function() result;

  @override
  Future<Object> runJavaScriptReturningResult(String script) => result();
}

void main() {
  test('reports the iPhone WebKit error as an unavailable editor', () async {
    final controller = _SnapshotController(
      () async => throw PlatformException(code: 'FWFEvaluateJavaScriptError'),
    );
    await expectLater(
      readJournalEditorSnapshot(controller),
      throwsA(isA<JournalEditorUnavailable>()),
    );
  });

  test(
    'reload seeds the editor with the latest draft and its position',
    () async {
      const document = JournalDocument(
        id: 'note',
        title: 'Study',
        html: '<p>Previously saved</p>',
        revision: 1,
        updated: 1,
      );
      final position = {'from': 2, 'to': 3, 'scroll': 15};
      final controller = _SnapshotController(
        () async => jsonEncode(
          jsonEncode({'html': '<p>Current draft</p>', 'position': position}),
        ),
      );
      final snapshot = await readJournalEditorSnapshot(controller);
      final reloaded = journalEditorHtml(document, snapshot: snapshot);
      expect(snapshot.html, '<p>Current draft</p>');
      expect(jsonDecode(snapshot.position), position);
      expect(reloaded, contains('Current draft'));
      expect(reloaded, isNot(contains('Previously saved')));
    },
  );
}
