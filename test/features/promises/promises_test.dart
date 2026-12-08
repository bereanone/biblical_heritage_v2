import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/promises_audio.dart';
import 'package:studybible2/features/promises/presentation/promises_dialog.dart';

void main() {
  final content = jsonEncode([
    {
      'promise_number': 1,
      'category': 'Hope',
      'promise_text': 'First promise',
      'reference': 'John 3:16',
    },
    {
      'promise_number': 2,
      'category': 'Hope',
      'promise_text': 'Second promise',
      'reference': 'Ps. 46:1',
    },
    {
      'promise_number': 3,
      'category': 'Peace',
      'promise_text': 'Third promise',
      'reference': 'John 14:27',
    },
  ]);

  test(
    'preserves source records and saves independently of other settings',
    () async {
      final settings = <String, String>{'reader.position': 'John 9:2'};
      final repo = PromisesRepository(
        loadContent: () async => content,
        loadSetting: (key) async => settings[key],
        saveSetting: (key, value) async {
          settings[key] = value;
        },
      );
      expect((await repo.loadAll()).length, 3);
      await repo.save({3, 1});
      expect(await repo.loadSaved(), {1, 3});
      expect(settings['reader.position'], 'John 9:2');
      await repo.save({3});
      expect(await repo.loadSaved(), {3});
    },
  );

  test(
    'another promise avoids immediate repeats and stays inside the topic',
    () async {
      final entries = await PromisesRepository(
        loadContent: () async => content,
        loadSetting: (_) async => null,
      ).loadAll();
      final hope = entries.where((entry) => entry.topic == 'Hope').toList();
      expect(anotherPromise(hope, 1, Random(1)).number, 2);
      expect(anotherPromise([entries.last], 3, Random(1)).number, 3);
    },
  );

  test('audio handles exact verses, lists, ranges and Roman book numbers', () {
    expect(parsePromiseReference('Jer. 10:10, 11'), [
      (book: 'Jeremiah', chapter: 10, verse: 10),
      (book: 'Jeremiah', chapter: 10, verse: 11),
    ]);
    expect(parsePromiseReference('I John 5:4').single.book, '1 John');
    expect(parsePromiseReference('Ps. 23:1-3').length, 3);
    expect(() => parsePromiseReference('Titus 1, 2'), throwsFormatException);
    expect(
      () => parsePromiseReference('John 3:16; unknown'),
      throwsFormatException,
    );
    expect(() => parsePromiseReference('John 3:19-16'), throwsFormatException);
  });

  test('bundled source has unique IDs and preserves all 363 records', () {
    final rows =
        jsonDecode(File('assets/promises/promises.json').readAsStringSync())
            as List;
    expect(rows.length, 363);
    expect(rows.map((r) => r['promise_number']).toSet().length, 363);
    expect(rows.every((r) => (r['promise_text'] as String).isNotEmpty), isTrue);
  });

  for (final mode in [AppThemeMode.sepia, AppThemeMode.night]) {
    testWidgets('topics, saved promises and return position in ${mode.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final settings = <String, String>{};
      final repo = PromisesRepository(
        loadContent: () async => content,
        loadSetting: (key) async => settings[key],
        saveSetting: (key, value) async {
          settings[key] = value;
        },
      );
      final scroll = ScrollController(initialScrollOffset: 500);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(mode),
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: List.generate(
                100,
                (index) => SizedBox(height: 50, child: Text('Verse $index')),
              ),
            ),
            floatingActionButton: Builder(
              builder: (context) => FloatingActionButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PromisesDialog(repository: repo),
                ),
                child: const Text('P'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Topics'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Peace');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Peace'));
      await tester.pumpAndSettle();
      expect(find.text('Third promise'), findsOneWidget);
      await tester.tap(find.text('Save promise'));
      await tester.pumpAndSettle();
      expect(await repo.loadSaved(), {3});
      await tester.tap(find.text('Promises'));
      await tester.pumpAndSettle();
      expect(find.text('My promises'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove from my promises'));
      await tester.pumpAndSettle();
      expect(await repo.loadSaved(), isEmpty);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close promises'));
      await tester.pumpAndSettle();
      expect(scroll.offset, 500);
      expect(tester.takeException(), isNull);
    });
  }
}
