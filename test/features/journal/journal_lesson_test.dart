import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_export.dart';
import 'package:studybible2/features/journal/data/journal_lesson_repository.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/dictionary/data/webster_dictionary.dart';
import 'package:studybible2/features/journal/presentation/journal_lesson_source.dart';
import 'package:studybible2/features/sabbath_school/data/adult_lesson_repository.dart';
import 'package:studybible2/features/library/presentation/library_verse_popup.dart';

void main() {
  late Directory temp;
  late JournalRepository journal;
  final day = DateTime(2026, 11, 12);
  const body =
      '<p>Admonition.</p><p><code>What would you do?</code></p>'
      '<p><a class="verse" verse="John316">John 3:16</a></p>';
  const verse = 'Passage from the test lesson.';

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('journal-lesson-');
    journal = JournalRepository(databasePath: '${temp.path}/journal.sqlite');
  });
  tearDown(() async {
    await (await journal.database).close();
    await temp.delete(recursive: true);
  });

  Future<String> feed(Uri uri) async {
    if (uri.path.endsWith('/2026-04/index.json')) {
      return jsonEncode({
        'lessons': [
          {'id': '07', 'start_date': '07/11/2026', 'end_date': '13/11/2026'},
        ],
      });
    }
    expect(uri.path, endsWith('/2026-04/lessons/07/days/06/read/index.json'));
    return jsonEncode({
      'date': '12/11/2026',
      'title': 'Thursday study',
      'content': body,
      'bible': [
        {
          'name': 'KJV',
          'verses': {'John316': '<p>$verse</p>'},
        },
      ],
    });
  }

  test('loads the exact day and reopens its questions offline', () async {
    final online = JournalLessonRepository(journal, fetch: feed);
    final reading = await online.load(day);
    expect(reading.title, 'Thursday study');
    expect(reading.html, contains('What would you do?'));
    final offline = JournalLessonRepository(
      journal,
      fetch: (uri) async => throw StateError('Unexpected download: $uri'),
    );
    expect((await offline.load(day)).verses['John316'], contains(verse));
  });

  test('Quarterly updater archives the full week for offline access', () async {
    SharedPreferences.setMockInitialValues({});
    const weekdays = [
      'saturday',
      'sunday',
      'monday',
      'tuesday',
      'wednesday',
      'thursday',
      'friday',
    ];
    final downloaded = <int>[];
    final readings = JournalLessonRepository(
      journal,
      fetch: (uri) async {
        if (uri.path.endsWith('/2026-04/index.json')) return feed(uri);
        if (uri.path.endsWith('/lessons/07/index.json')) {
          return jsonEncode({
            'days': [
              {'id': '07', 'date': '13/11/2026'},
              {'id': 'inside-story', 'date': '13/11/2026'},
            ],
          });
        }
        if (uri.pathSegments[8] == 'inside-story') {
          return jsonEncode({
            'id': 'inside-story',
            'date': '13/11/2026',
            'title': 'Inside Story',
            'content': '<p>Companion reading.</p>',
          });
        }
        final dayNumber = int.parse(uri.pathSegments[8]);
        downloaded.add(dayNumber);
        if (dayNumber == 4) throw const FormatException('Unpublished day');
        return jsonEncode({
          'date': '${dayNumber + 6 < 10 ? '0' : ''}${dayNumber + 6}/11/2026',
          'title': 'Reading $dayNumber',
          'content': body,
        });
      },
    );
    final updater = AdultLessonRepository(
      journalReadings: readings,
      fetch: (uri) async => switch (uri.path) {
        '/study-guides/lesson-archives/' =>
          '<a href="/quarter/">2026 Q4: Study</a>',
        '/quarter/' =>
          '<table><tr><td>7</td><td><a href="/texts/">Texts</a></td>'
              '<td>November 7–November 13</td></tr></table>',
        '/texts/' => [
          for (final day in weekdays)
            '<div id="day-$day"><div class="bible-reference"><h5>John 3:16</h5></div></div>',
        ].join(),
        _ => throw StateError('Unexpected URL $uri'),
      },
    );
    expect((await updater.loadDate(day)).references, ['John 3:16']);
    await updater.preloadQuarter();
    expect(downloaded.first, 6);
    expect(downloaded, unorderedEquals([1, 2, 3, 4, 5, 6, 7]));
    final saved = await readings.archive();
    expect(saved.map((entry) => entry.title), [
      'Reading 7',
      'Reading 6',
      'Reading 5',
      'Reading 3',
      'Reading 2',
      'Reading 1',
    ]);
    final offline = JournalLessonRepository(
      journal,
      fetch: (_) async => throw StateError('Archive made a network request'),
    );
    expect(
      (await offline.load(saved.first.date)).html,
      allOf(contains('What would you do?'), contains('Companion reading.')),
    );
  });

  testWidgets(
    'phone lesson reserves a single row for navigation in both orientations',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = JournalLessonRepository(journal, fetch: feed);
      await tester.runAsync(
        () => journal.saveLessonReading(
          '2026-11-12',
          'Thursday study',
          jsonEncode({
            'title': 'Thursday study',
            'weekly_title': 'A week-long theme',
            'content': List.filled(18, '<p>A reading paragraph.</p>').join(),
          }),
        ),
      );
      var textScale = 1.0;
      DateTime? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            appBar: AppBar(title: const Text('Sabbath School')),
            body: StatefulBuilder(
              builder: (_, setState) => JournalLessonSource(
                date: day,
                repository: repository,
                linked: false,
                textScale: textScale,
                onTextScaleChanged: (value) =>
                    setState(() => textScale = value),
                onDateChanged: (value) => picked = value,
                onNotes: () {},
                onLink: () {},
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 20; attempt++) {
          await tester.pump();
          if (find.text('A week-long theme').evaluate().isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      });
      await tester.pumpAndSettle();

      final reading = find.byType(ListView);
      expect(
        find.descendant(of: reading, matching: find.text('A week-long theme')),
        findsOneWidget,
      );
      expect(tester.getSize(reading).height, greaterThan(700));
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(tester.getSize(reading).height, greaterThan(260));
      expect(find.byTooltip('Previous day'), findsOneWidget);
      expect(find.byTooltip('Next week'), findsOneWidget);
      expect(find.text('Archive'), findsNothing);

      await tester.tap(find.byTooltip('Lesson options'));
      await tester.pumpAndSettle();
      expect(find.text('Archive'), findsOneWidget);
      await tester.tap(find.text('Increase lesson text size'));
      await tester.pumpAndSettle();
      expect(textScale, closeTo(1.1, 0.001));
      await tester.tap(find.byTooltip('Previous day'));
      expect(picked, DateTime.utc(2026, 11, 11));

      await tester.drag(reading, const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Lesson options').hitTestable(), findsOneWidget);
      expect(find.text('A week-long theme').hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a verse opens a themed popup and returns to the lesson', (
    tester,
  ) async {
    final repository = JournalLessonRepository(journal, fetch: feed);
    await tester.runAsync(() => repository.load(day));
    var lessonScale = 1.2;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => JournalLessonSource(
              date: day,
              repository: repository,
              linked: true,
              textScale: lessonScale,
              onTextScaleChanged: (value) =>
                  setState(() => lessonScale = value),
              onDateChanged: (_) {},
              onNotes: () {},
              onLink: () {},
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      // Allow asynchronous SQLite work to finish outside the widget fake clock.
      for (var attempt = 0; attempt < 20; attempt++) {
        await tester.pump();
        if (find.text('Thursday study').evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('What would you do?', findRichText: true), findsOneWidget);
    final paragraph = find.byWidgetPredicate(
      (widget) =>
          widget is Text && widget.textSpan?.toPlainText() == 'Admonition.',
    );
    double? bodySize() => tester.widget<Text>(paragraph).style?.fontSize;
    final baseSize = Theme.of(
      tester.element(paragraph),
    ).textTheme.bodyLarge!.fontSize!;
    expect(bodySize(), closeTo(baseSize * 1.2, 0.001));
    await tester.tap(find.byTooltip('Increase lesson text size'));
    await tester.pumpAndSettle();
    expect(bodySize(), closeTo(baseSize * 1.3, 0.001));
    final reference = find.text('John 3:16', findRichText: true);
    // Text takes the width of the pane, while the link occupies its first line.
    await tester.tapAt(tester.getTopLeft(reference) + const Offset(15, 10));
    await tester.pumpAndSettle();
    expect(find.text(verse), findsOneWidget);
    expect(
      tester
          .widget<LibraryVersePopup>(find.byType(LibraryVersePopup))
          .fontScale,
      closeTo(1.3, 0.001),
    );
    expect(
      tester
          .widget<LibraryVersePopup>(find.byType(LibraryVersePopup))
          .openCitedVerseOnTap,
      isTrue,
    );
    expect(
      Theme.of(tester.element(find.byType(AlertDialog))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byTooltip('Close verse popup'));
    await tester.pumpAndSettle();
    expect(find.text('What would you do?', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('Decrease lesson text size'));
    await tester.pumpAndSettle();
    expect(bodySize(), closeTo(baseSize * 1.2, 0.001));
    // The drag below uses the original font size and its coordinates.
    for (var step = 0; step < 2; step++) {
      await tester.tap(find.byTooltip('Decrease lesson text size'));
      await tester.pumpAndSettle();
    }

    final reading = find.text('Admonition.', findRichText: true);
    final start = tester.getTopLeft(reading) + const Offset(2, 10);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(20, 0));
    await mouse.moveBy(const Offset(140, 0));
    await mouse.up();
    await tester.pump();
    expect(find.text('Range Actions'), findsNothing);
    await tester.tapAt(
      start + const Offset(38, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Range Actions'), findsOneWidget);
    expect(find.text('Copy With Citation'), findsOneWidget);
    final entry = await tester.runAsync(
      () => WebsterDictionary.instance.lookup('“Admonition.”'),
    );
    expect(entry?.headword, 'admonition');
    expect(entry?.text, contains('1 Corinthians 10:11'));
    expect(websterLookupTerm('1 Corinthians 10:11'), isNull);

    await tester.tap(find.text('Define'));
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 30; attempt++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find
            .textContaining('Gentle reproof', findRichText: true)
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Webster’s 1828'), findsOneWidget);
    expect(
      find.textContaining('Gentle reproof', findRichText: true),
      findsOneWidget,
    );
    expect(
      Theme.of(tester.element(find.byType(AlertDialog))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('What would you do?', findRichText: true), findsOneWidget);
  });
  testWidgets('each Quarterly reference in a shared link opens independently', (
    tester,
  ) async {
    const labels =
        'Matt. 5:17–48; 1 Cor. 16:20; Matt. 4:1–11; Luke 10:25–28; '
        'Luke 24:25–27, 44–49';
    const groupedKey =
        'Matt517-Matt548,1Cor1620,Matt41-Matt411,Luke1025-Luke1028,'
        'Luke2425-Luke2427,Luke2444-Luke2449';
    final repository = JournalLessonRepository(
      journal,
      fetch: (uri) async => uri.path.endsWith('/read/index.json')
          ? jsonEncode({
              'date': '12/11/2026',
              'title': 'Interpreting Prophetic Writings',
              'content':
                  '<h3>Read for This Week’s Study</h3>'
                  '<p><a class="verse" verse="$groupedKey">$labels</a>.</p>'
                  '<p><a class="verse" verse="John316,John41">'
                  'John 3:16; see also 4:1</a></p>',
              'bible': [
                {
                  'name': 'KJV',
                  'verses': {
                    groupedKey:
                        '<h2>Matthew 5:17-48</h2> First Matthew passage.'
                        '<h2>1 Corinthians 16:20</h2> Corinthian greeting.'
                        '<h2>Matthew 4:1-11</h2> Second Matthew passage.'
                        '<h2>Luke 10:25-28</h2> The lawyer speaks.'
                        '<h2>Luke 24:25-27</h2> On the road.'
                        '<h2>Luke 24:44-49</h2> In Jerusalem.',
                    'John316,John41':
                        '<h2>John 3:16</h2> First chapter here.'
                        '<h2>John 4:1</h2> Second chapter here.',
                  },
                },
              ],
            })
          : feed(uri),
    );
    await tester.binding.setSurfaceSize(const Size(454, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() => repository.load(day));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: JournalLessonSource(
            date: day,
            repository: repository,
            linked: false,
            onDateChanged: (_) {},
            onNotes: () {},
            onLink: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 20; attempt++) {
        await tester.pump();
        if (find.text('$labels.', findRichText: true).evaluate().isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await tester.pumpAndSettle();

    Future<void> tapAtText(String line, String words) async {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(line, findRichText: true),
      );
      final start = line.indexOf(words);
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: start,
              extentOffset: start + words.length,
            ),
          )
          .first;
      await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
    }

    await tapAtText('$labels.', ';');
    expect(find.byType(AlertDialog), findsNothing);
    for (final (reference, text) in [
      ('Matt. 5:17–48', 'First Matthew passage.'),
      ('1 Cor. 16:20', 'Corinthian greeting.'),
      ('Matt. 4:1–11', 'Second Matthew passage.'),
      ('Luke 10:25–28', 'The lawyer speaks.'),
      ('Luke 24:25–27, 44–49', 'On the road.'),
    ]) {
      await tapAtText('$labels.', reference);
      expect(find.text(reference), findsOneWidget);
      final passage = tester
          .widget<EditableText>(find.byType(EditableText))
          .controller
          .text;
      expect(passage, contains(text));
      if (reference.startsWith('Luke 24')) {
        expect(passage, contains('In Jerusalem.'));
      } else {
        expect(passage, isNot(contains('In Jerusalem.')));
      }
      if (reference != 'Matt. 5:17–48') {
        expect(passage, isNot(contains('First Matthew passage.')));
      }
      await tester.tap(find.byTooltip('Close verse popup'));
      await tester.pumpAndSettle();
    }
    await tapAtText('John 3:16; see also 4:1', '4:1');
    expect(find.text('John 4:1'), findsOneWidget);
    final passage = tester
        .widget<EditableText>(find.byType(EditableText))
        .controller
        .text;
    expect(passage, contains('Second chapter here.'));
    expect(passage, isNot(contains('First chapter here.')));
  });

  testWidgets(
    'an unlinked note saves, links, reopens, and shares lesson entries',
    (tester) async {
      final readings = JournalLessonRepository(journal, fetch: feed);
      final link = JournalContext.lesson(day);
      final note = (await tester.runAsync(() async {
        await readings.load(day);
        return journal.create();
      }))!;
      var failLinkRefresh = false;
      Widget pane() => MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: JournalLessonSource(
            date: day,
            repository: readings,
            documentId: note.id,
            linked: false,
            onDateChanged: (_) {},
            onNotes: () {},
            onLink: () {},
            onAnnotationSaved: (_) async {
              if (failLinkRefresh) throw StateError('Link refresh failed');
            },
          ),
        ),
      );
      Future<void> waitFor(Finder expected) async {
        for (var attempt = 0; attempt < 30; attempt++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (expected.evaluate().isNotEmpty) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(expected, findsOneWidget);
      }

      await tester.pumpWidget(pane());
      final field = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Your answer',
      );
      await waitFor(field);
      await tester.enterText(field, 'My private answer <3');
      await tester.pump();
      await tester.tap(find.text('Save answer'));
      await waitFor(find.text('Saved'));

      await tester.tap(find.byTooltip('Add margin note').first);
      await tester.pumpAndSettle();
      failLinkRefresh = true;
      expect(find.text('Add margin note'), findsOneWidget);
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Margin note',
        ),
        'A separate margin note.',
      );
      await tester.tap(find.text('Save note'));
      await waitFor(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text && widget.data == 'A separate margin note.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Could not save the margin note.'), findsNothing);
      final entries = (await tester.runAsync(
        () => journal.lessonAnnotations(note.id, day: day),
      ))!;
      expect(
        entries.map((entry) => entry.kind),
        unorderedEquals([
          JournalAnnotationKind.answer,
          JournalAnnotationKind.marginNote,
        ]),
      );
      final links = (await tester.runAsync(() => journal.contexts(note.id)))!;
      expect(links.single.key, link.key);
      final exported = journalDocumentHtml(note, [link], annotations: entries);
      expect(exported, contains('My private answer &lt;3'));
      expect(exported, contains('A separate margin note.'));
      expect(exported, contains('2026-11-12'));

      final portable = JournalDocumentFile.decode(
        JournalDocumentFile(
          title: 'Shared Journal',
          html: '<p onclick="evil()"><b>Note</b></p><script>evil()</script>',
          links: links,
          annotations: entries,
        ).encode(),
      );
      expect(portable.html, '<p><b>Note</b></p>');
      final imported = (await tester.runAsync(
        () => journal.create(
          title: portable.title,
          html: portable.html,
          links: portable.links,
          annotations: portable.annotations,
        ),
      ))!;
      expect(imported.id, isNot(note.id));
      final importedEntries = (await tester.runAsync(
        () => journal.lessonAnnotations(imported.id),
      ))!;
      expect(
        importedEntries.map((entry) => entry.text),
        entries.map((entry) => entry.text),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(pane());
      await waitFor(find.text('My private answer <3'));
      expect(find.text('A separate margin note.'), findsOneWidget);
    },
  );
}
