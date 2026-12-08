import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/add_promise_dialog.dart';
import 'package:studybible2/features/promises/presentation/promises_dialog.dart';
import 'package:studybible2/features/reader/presentation/viewer_range_actions_sheet.dart';

void main() {
  late Map<String, String> settings;
  late List<PromiseEntry> entries;
  PromisesRepository repository() => PromisesRepository(
    loadContent: () async => jsonEncode([
      for (var i = 1; i <= 4; i++)
        {
          'promise_number': i,
          'category': i <= 2 ? 'Hope' : 'Faith',
          'promise_text': 'Promise $i',
          'reference': 'John 3:$i',
        },
    ]),
    loadSetting: (key) async => settings[key],
    saveSetting: (key, value) async {
      settings[key] = value;
    },
  );
  setUp(() async {
    settings = {'reader.position': 'John 9:2'};
    entries = await repository().loadAll();
  });
  test(
    'shuffle survives reopening and avoids repeats for a full cycle',
    () async {
      final seen = <int>[];
      for (var i = 0; i < 8; i++) {
        seen.add((await repository().next(entries, random: Random(i))).number);
      }
      expect(seen.take(4).toSet().length, 4);
      expect(seen.skip(4).toSet().length, 4);
      expect(seen[4], isNot(seen[3]));
      expect(settings['reader.position'], 'John 9:2');
    },
  );
  test('topic cycles survive switching topics and reopening', () async {
    final hope = entries.where((e) => e.topic == 'Hope').toList();
    final first = await repository().next(
      hope,
      topic: 'Hope',
      random: Random(1),
    );
    await repository().next(
      entries.where((e) => e.topic == 'Faith').toList(),
      topic: 'Faith',
    );
    expect(
      (await repository().next(hope, topic: 'Hope')).number,
      isNot(first.number),
    );
  });
  test(
    'new promises enter an existing cycle without replaying seen promises',
    () async {
      final first = await repository().next(
        entries.take(2).toList(),
        random: Random(1),
      );
      final second = await repository().next(entries, random: Random(2));
      expect(second.number, isNot(first.number));
    },
  );
  test(
    'personal selection preserves text, category, lookup and saved state',
    () async {
      final entry = await repository().addPersonal(
        text: 'Exact selected words.',
        reference: 'John 3:16–17',
        lookupReference: 'John 3:16; John 3:17',
        category: '  Family prayers  ',
      );
      expect(entry.number, lessThan(0));
      final reopened = repository();
      final loaded = (await reopened.loadAll()).last;
      expect(loaded.text, 'Exact selected words.');
      expect(loaded.topic, 'Family prayers');
      expect(loaded.playbackReference, 'John 3:16; John 3:17');
      expect(await reopened.loadSaved(), contains(entry.number));
      final duplicate = await reopened.addPersonal(
        text: loaded.text,
        reference: loaded.reference,
        lookupReference: loaded.playbackReference,
        category: loaded.topic,
      );
      expect(duplicate.number, entry.number);
      expect((await reopened.loadAll()).length, 5);
      expect(settings['reader.position'], 'John 9:2');
    },
  );
  testWidgets(
    'category pop-up requires a category and saves a newly typed category',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => AddPromiseDialog(
                    text: 'Selected text',
                    reference: 'Psalm 34:4',
                    lookupReference: 'Psalms 34:4',
                    repository: repository(),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add promise'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a category before saving.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'My new category');
      await tester.tap(find.text('Add promise'));
      await tester.pumpAndSettle();
      expect(find.byType(AddPromiseDialog), findsNothing);
      expect((await repository().loadAll()).last.topic, 'My new category');
    },
  );
  testWidgets(
    'reference closes popup with its exact Bible block; cancel leaves it unchanged',
    (tester) async {
      int? result;
      String? openedReference;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<int>(
                    context: context,
                    builder: (_) => PromisesDialog(
                      repository: repository(),
                      resolvePassage: (ref) async {
                        openedReference = ref;
                        return 1234;
                      },
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final ref = find.widgetWithIcon(TextButton, Icons.menu_book);
      await tester.tap(ref);
      await tester.pumpAndSettle();
      expect(result, 1234);
      expect(openedReference, startsWith('John 3:'));
      expect(find.byType(PromisesDialog), findsNothing);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close promises'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    },
  );
  testWidgets('Range Actions exposes promise addition in enabled Mac flow', (
    tester,
  ) async {
    ViewerRangeAction? result;
    await tester.binding.setSurfaceSize(const Size(1100, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showViewerRangeActionsSheet(
                  context,
                  payload: const ViewerRangeActionsPayload(
                    label: 'John 3:16',
                    previewText: 'Selected text',
                    startLabel: 'John 3:16',
                    endLabel: 'John 3:16',
                  ),
                  fontScale: 1,
                  allowPromises: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add to promise lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to promise lists'));
    await tester.pumpAndSettle();
    expect(result, ViewerRangeAction.addToPromises);
  });
  test(
    'personal removals can be restored after reopening, with original identity',
    () async {
      final entry = await repository().addPersonal(
        text: 'Selected words',
        reference: 'John 3:16',
        lookupReference: 'John 3:16',
        category: 'Family',
      );
      await repository().setPersonalRemoved(entry.number, true);
      expect(
        (await repository().loadAll()).map((e) => e.number),
        isNot(contains(entry.number)),
      );
      expect((await repository().loadRemoved()).single.number, entry.number);
      await repository().setPersonalRemoved(entry.number, false);
      expect((await repository().loadAll()).last.number, entry.number);
      expect(await repository().loadSaved(), contains(entry.number));
      await repository().changePersonalCategory(entry.number, 'Hope');
      expect((await repository().loadAll()).last.topic, 'Hope');
      expect((await repository().loadAll()).last.text, 'Selected words');
    },
  );
  test('a personal list name persists without altering promises', () async {
    await repository().saveTitle("Dean’s Promises");
    expect(await repository().loadTitle(), "Dean’s Promises");
    expect((await repository().loadAll()).length, 4);
    expect(settings['reader.position'], 'John 9:2');
  });
}
