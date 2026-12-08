import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_history_limit_notice.dart';
import 'package:studybible2/features/journal/presentation/journal_version_history.dart';

void main() {
  const limit = JournalRepository.maxHistoryVersions;

  test('the notice appears at 90% of the limit and explains roll-off when full',
      () {
    expect(limit, 100);
    expect(journalHistoryLimitNotice(0), isNull);
    expect(journalHistoryLimitNotice(89), isNull);
    expect(journalHistoryLimitNotice(90), contains('90 of its 100 versions'));
    expect(journalHistoryLimitNotice(99), contains('99 of its 100 versions'));
    final full = journalHistoryLimitNotice(100)!;
    expect(full, contains('reached that limit'));
    expect(full, contains('oldest are removed'));
    expect(full, contains('90 days'));
  });

  /// [count] stored versions that all look the same, so the list shows one.
  List<Map<String, Object?>> copies(int count) => [
    for (var i = 0; i < count; i++)
      {
        'saved': DateTime.now()
            .subtract(Duration(minutes: i + 1))
            .millisecondsSinceEpoch,
        'title': 'Study',
        'html': '<p>Same text</p>',
        'reason': 'Autosave',
      },
  ];

  Future<void> open(WidgetTester tester, int count) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showJournalVersionHistory(
              context,
              versions: copies(count),
              currentTitle: 'Study',
              currentHtml: '<p>Newer text</p>',
            ),
            child: const Text('History'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
  }

  testWidgets('no notice below the threshold', (tester) async {
    await open(tester, 89);
    expect(find.textContaining('versions older than', findRichText: true),
        findsNothing);
    expect(find.byType(JournalHistoryLimitNotice), findsNothing);
  });

  testWidgets(
    'retained records are counted before copies are hidden; one notice, readable by screen readers',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, limit);
      // 100 stored copies collapse to one listed saved version, yet the
      // notice reflects the 100 records the limit applies to.
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.byType(JournalHistoryLimitNotice), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('reached that limit')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('a near-limit notice shows the retained count', (tester) async {
    await open(tester, 95);
    expect(find.textContaining('95 of its 100 versions'), findsOneWidget);
  });
}
