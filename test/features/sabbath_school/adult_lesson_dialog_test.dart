import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/library/presentation/library_verse_popup.dart';
import 'package:studybible2/features/reader/presentation/viewer_return_bar.dart';
import 'package:studybible2/features/sabbath_school/data/adult_lesson_repository.dart';
import 'package:studybible2/features/sabbath_school/presentation/adult_lesson_dialog.dart';

void main() {
  testWidgets('L opens today and contains day, week, archive, and quarter navigation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final today = lessonDate(DateTime.now());
    final month = ((today.month - 1) ~/ 3) * 3 + 1;
    final next = DateTime.utc(today.year, month + 3);

    final requests = <String>[];
    final week = today.subtract(
      Duration(days: today.weekday % 7 == 6 ? 0 : (today.weekday + 1) % 7),
    );
    final followingWeek = week.add(const Duration(days: 7));
    final followingWeekLoaded = Completer<void>();
    final nextWeek = next.subtract(Duration(days: (next.weekday + 1) % 7));
    String label(DateTime date) =>
        '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]} ${date.day}';
    String rows(List<DateTime> starts) =>
        '<table>${starts.map((start) => '<tr><td>1</td><td><a href="/week">Week</a>'
            '<a href="/texts-${start.day}">Bible Texts</a></td>'
            '<td>${label(start)}–${label(start.add(const Duration(days: 6)))}</td></tr>').join()}</table>';
    final repository = AdultLessonRepository(
      fetch: (uri) async {
        requests.add(uri.path);
        if (uri.path == '/texts-${followingWeek.day}') {
          await followingWeekLoaded.future;
        }
        return switch (uri.path) {
          '/study-guides/lesson-archives/' =>
            '<a href="/today/">${today.year} Q${(today.month + 2) ~/ 3}</a>'
                '<a href="/next/">${next.year} Q${(next.month + 2) ~/ 3}</a>',
          '/today/' => rows([
            week,
            if (followingWeek.isBefore(next)) followingWeek,
          ]),
          '/next/' => rows([nextWeek]),
          _ =>
            [
                  'saturday',
                  'sunday',
                  'monday',
                  'tuesday',
                  'wednesday',
                  'thursday',
                  'friday',
                ]
                .map(
                  (day) =>
                      '<div id="day-$day">'
                      '<div class="bible-reference"><h5>John 1:1</h5></div>'
                      '<div class="bible-reference"><h5>John 2:1–18</h5></div></div>',
                )
                .join(),
        };
      },
    );
    addTearDown(repository.stopUpdates);
    // This test exercises navigation. The local verse database can still
    // be loading while the dialog and its date controls are visible.
    Future<void> paint() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    AdultLessonPassage? destination;
    Future<List<LibraryPopupVerse>> verses(String reference) async => [
      if (reference == 'John 1:1')
        const LibraryPopupVerse(
          LibraryVerseTarget(43, 1, 1),
          'John 1:1',
          'In the beginning was the Word.',
          blockId: 26000,
        )
      else
        for (var verse = 1; verse <= 18; verse++)
          LibraryPopupVerse(
            LibraryVerseTarget(43, 2, verse),
            'John 2:$verse',
            'Verse $verse in the lesson reading.',
            blockId: 26050 + verse,
          ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => StatefulBuilder(
            builder: (context, update) {
              Future<void> open({AdultLessonReturnPosition? returnTo}) async {
                final passage = await showDialog<AdultLessonPassage>(
                  context: context,
                  builder: (_) => AdultLessonDialog(
                    repository: repository,
                    fontScale: 1,
                    returnPosition: returnTo,
                    loadVerses: verses,
                  ),
                );
                if (context.mounted && passage != null) {
                  update(() => destination = passage);
                }
              }

              return Scaffold(
                body: Column(
                  children: [
                    TextButton(onPressed: open, child: const Text('L')),
                    if (destination case final source?)
                      ViewerReturnBar(
                        label: 'Back to Sabbath School',
                        dismissLabel: 'Dismiss return to Sabbath School',
                        onReturn: () {
                          update(() => destination = null);
                          open(returnTo: source.position);
                        },
                        onDismiss: () => update(() => destination = null),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    expect(requests, isEmpty);
    expect(find.text('Archive'), findsNothing);
    expect(find.byTooltip('Next quarter'), findsNothing);
    await tester.tap(find.text('L'));
    await paint();
    final dialog = find.byType(AlertDialog);
    String shown(DateTime date) =>
        MaterialLocalizations.of(tester.element(dialog)).formatFullDate(date);
    expect(find.text(shown(today)), findsOneWidget);
    final weeklyTitle = find.text('Week');
    expect(tester.widget<Text>(weeklyTitle).textAlign, TextAlign.center);
    expect(
      tester.getCenter(weeklyTitle).dx,
      closeTo(tester.getCenter(dialog).dx, 1),
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Archive')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.byTooltip('Next quarter')),
      findsOneWidget,
    );

    if (followingWeek.isBefore(next)) {
      final nextFriday = today.add(const Duration(days: 7));
      final previousDay = nextFriday.subtract(const Duration(days: 1));
      await tester.tap(find.byTooltip('Next week'));
      await paint();
      expect(find.text(shown(nextFriday)), findsOneWidget);
      await tester.tap(find.byTooltip('Previous day'));
      await paint();
      expect(find.text(shown(previousDay)), findsOneWidget);

      followingWeekLoaded.complete();
      await paint();
      expect(find.textContaining(shown(previousDay)), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await paint();
      expect(find.textContaining(shown(nextFriday)), findsOneWidget);
      await tester.tap(find.byTooltip('Previous week'));
      await paint();
      expect(find.text('${shown(today)} · Saved'), findsOneWidget);
    } else {
      followingWeekLoaded.complete();
    }

    await tester.tap(find.byTooltip('Next day'));
    await paint();
    expect(
      find.text('${shown(today.add(const Duration(days: 1)))} · Saved'),
      findsOneWidget,
    );
    expect(find.text('Refresh'), findsNothing);
    await tester.tap(find.text('John 2:1–18'));
    await paint();
    final scroll = tester
        .widget<PrimaryScrollController>(
          find
              .descendant(
                of: find.byType(AdultLessonDialog),
                matching: find.byType(PrimaryScrollController),
              )
              .first,
        )
        .controller!;
    expect(scroll.hasClients, isTrue);
    scroll.jumpTo(100);
    await paint();
    final verse = find.byTooltip('Open John 2:4 in Bible');
    await tester.ensureVisible(verse);
    await paint();
    final previousOffset = scroll.offset;
    expect(previousOffset, greaterThan(0));
    await tester.tap(verse);
    await paint();
    expect(destination?.blockId, 26054);
    expect(find.byType(AdultLessonDialog), findsNothing);
    expect(find.text('Back to Sabbath School'), findsOneWidget);

    final fetches = requests.length;
    await tester.tap(find.text('Back to Sabbath School'));
    await paint();
    expect(destination, isNull);
    expect(requests, hasLength(fetches));
    expect(
      find.text('${shown(today.add(const Duration(days: 1)))} · Saved'),
      findsOneWidget,
    );
    expect(find.byTooltip('Open John 2:4 in Bible'), findsOneWidget);
    final restored = tester
        .widget<PrimaryScrollController>(
          find
              .descendant(
                of: find.byType(AdultLessonDialog),
                matching: find.byType(PrimaryScrollController),
              )
              .first,
        )
        .controller!;
    expect(restored.offset, closeTo(previousOffset, 1));

    await tester.tap(verse);
    await paint();
    expect(destination?.blockId, 26054);
    await tester.tap(find.byTooltip('Dismiss return to Sabbath School'));
    await paint();
    expect(destination, isNull);
    expect(find.byType(AdultLessonDialog), findsNothing);

    final beforeReopen = requests.length;
    await tester.tap(find.text('L'));
    await paint();
    expect(requests.length, greaterThan(beforeReopen));
    expect(find.text(shown(today)), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await paint();
    await tester.tap(find.byTooltip('Previous day'));
    await paint();
    expect(find.text('${shown(today)} · Saved'), findsOneWidget);

    await tester.tap(find.text('Archive'));
    await paint();
    expect(find.text('Browse archived lesson dates'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await paint();

    await tester.tap(find.byTooltip('Next quarter'));
    await paint();
    expect(find.text(shown(nextWeek)), findsOneWidget);
    await tester.tap(find.text('Close'));
    await paint();
    await tester.tap(find.text('L'));
    await paint();
    expect(find.text(shown(today)), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    repository.stopUpdates();
  });
}
