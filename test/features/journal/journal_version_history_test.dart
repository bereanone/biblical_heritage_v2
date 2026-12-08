import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/presentation/journal_version_diff.dart';
import 'package:studybible2/features/journal/presentation/journal_version_history.dart';

Map<String, Object?> _row(
  DateTime saved,
  String html, [
  String reason = 'Autosave',
]) => {
  'saved': saved.millisecondsSinceEpoch,
  'title': 'Timeline',
  'html': html,
  'reason': reason,
};

void main() {
  test('page text keeps paragraphs and table cells apart', () {
    expect(
      journalPlainText(
        '<p>Timeline</p><table><tr><td>left</td><td>right</td></tr></table>'
        '<p>Beloved,<br>now</p>',
      ),
      'Timeline\nleft   right\nBeloved,\nnow',
    );
  });

  test('days and times read plainly', () {
    final now = DateTime(2026, 12, 6, 9);
    expect(journalVersionDay(DateTime(2026, 12, 6, 8), now), 'Today');
    expect(journalVersionDay(DateTime(2026, 12, 5, 8), now), 'Yesterday');
    expect(
      journalVersionDay(DateTime(2026, 12, 4, 8), now),
      'Friday, December 4',
    );
    expect(journalVersionDay(DateTime(2025, 3, 1), now), 'March 1, 2025');
    expect(journalVersionTime(DateTime(2026, 12, 6, 16, 5)), '4:05 PM');
  });

  test('copies are left out and each version says what it changed', () {
    final now = DateTime(2026, 12, 6, 9);
    final current = JournalVersion.current(
      title: 'Timeline',
      html: '<p>one two three four</p>',
    );
    final versions = journalDistinctVersions(current, [
      _row(now, '<p>one two three four</p>'),
      _row(now, '<p>one two</p>'),
      _row(now, '<p>one two</p>'),
      _row(now, '<p><b>one</b> two</p>', 'Before recovery'),
      _row(now, '<p>one gone</p>'),
    ]);
    expect(versions, hasLength(4));
    expect(versions.first.isCurrent, isTrue);
    expect(journalVersionSummary(versions[0], versions[1]), '2 words added');
    expect(
      journalVersionSummary(versions[1], versions[2]),
      'Formatting changed',
    );
    expect(versions[2].reason, 'Before an earlier version was restored');
    expect(
      journalVersionSummary(versions[2], versions[3]),
      '1 word added, 1 removed',
    );
    expect(journalVersionSummary(versions[3], null), 'Oldest saved version');
  });

  test('changes mark added and removed words', () {
    final lines = journalTextChanges('the old words', 'the new words');
    expect(
      [
        for (final part in lines.single)
          if (part.change != JournalChange.same)
            '${part.change.name}:${part.text}',
      ],
      ['removed:old', 'added:new'],
    );
  });

  for (final width in [1200.0, 360.0]) {
    testWidgets('preview then restore at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, Object?>? restored;
      final now = DateTime.now();
      final older = _row(
        now.subtract(const Duration(minutes: 5)),
        '<h2>Heading</h2><p>a <b>first</b> draft</p>'
        '<table><tr><td>left</td><td>right</td></tr></table>',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => restored = await showJournalVersionHistory(
                context,
                versions: [_row(now, '<p>final text</p>'), older],
                currentTitle: 'Timeline',
                currentHtml: '<p>final text</p>',
              ),
              child: const Text('History'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Version History'), findsOneWidget);
      // The saved copy of the current text is not listed again.
      expect(find.text('Current version'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      if (width < 700) {
        expect(find.text('Restore This Version'), findsNothing);
        await tester.tap(find.text('Oldest saved version'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Heading'), findsOneWidget);
      expect(find.textContaining('left'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Restore This Version'));
      await tester.pumpAndSettle();
      expect(restored, same(older));
    });
  }

  testWidgets('show changes highlights what a version changed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showJournalVersionHistory(
              context,
              versions: [
                _row(now, '<p>the new words</p>'),
                _row(now, '<p>the old words</p>'),
              ],
              currentTitle: 'Timeline',
              currentHtml: '<p>the newest words</p>',
            ),
            child: const Text('History'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('1 word added, 1 removed'), findsNWidgets(2));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final changed = tester
        .widgetList<RichText>(find.byType(RichText))
        .where((text) => text.text.toPlainText() == 'the oldnew words');
    expect(changed, hasLength(1));
  });

  test('hidden layout details do not make a new version', () {
    final current = JournalVersion.current(
      title: 'Timeline',
      html: '<p data-page="2" style="min-height:40px">Beloved</p>',
    );
    final versions = journalDistinctVersions(current, [
      _row(
        DateTime(2026),
        '<p data-page="1" style="min-height:20px">Beloved</p>',
      ),
      _row(DateTime(2026), '<p style="text-align:center">Beloved</p>'),
    ]);
    expect(versions, hasLength(2));
    expect(
      journalVersionSummary(versions[0], versions[1]),
      'Formatting changed',
    );
  });

  testWidgets('show changes explains a formatting-only version', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showJournalVersionHistory(
              context,
              versions: [
                _row(DateTime.now(), '<p><b>Beloved</b></p>'),
                _row(DateTime.now(), '<p>Beloved</p>'),
              ],
              currentTitle: 'Timeline',
              currentHtml: '<p><i>Beloved</i></p>',
            ),
            child: const Text('History'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.onChanged, isNotNull);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('No words changed'), findsOneWidget);
  });
}
