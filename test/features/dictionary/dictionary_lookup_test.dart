import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/dictionary/data/webster_dictionary.dart';
import 'package:studybible2/features/dictionary/presentation/dictionary_lookup.dart';
import 'package:studybible2/features/reader/presentation/viewer_strongs_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async {
    support = await Directory.systemTemp.createTemp('dictionary_lookup_');
    messenger.setMockMethodCallHandler(paths, (_) async => support.path);
    await StudyBibleDatabase.instance.initialize();
    await WebsterDictionary.instance.lookup('person');
  });

  tearDownAll(() async {
    await (await StudyBibleDatabase.instance.bible).close();
    messenger.setMockMethodCallHandler(paths, null);
    await support.delete(recursive: true);
  });

  test(
    'Strong’s prefixes narrow by language and keep their canonical IDs',
    () async {
      const repo = ViewerStrongsRepository();
      final prefix = await repo.searchNumbers(language: 'G', digits: '209');
      expect(prefix.map((entry) => entry.strongsId), contains('G2097'));
      expect(prefix.every((entry) => entry.language == 'G'), isTrue);
      final greek = await repo.searchNumbers(language: 'G', digits: '02097');
      expect(greek.single.strongsId, 'G2097');
      expect(greek.single.shortDefinition, 'to proclaim good news');
      final hebrew = await repo.searchNumbers(language: 'H', digits: '7225');
      expect(hebrew.single.strongsId, 'H7225');
      expect(
        await repo.loadOccurrenceCount(hebrew.single.strongsId),
        greaterThan(0),
      );
      expect(await repo.searchNumbers(language: 'H', digits: '7%'), isEmpty);
    },
  );

  testWidgets(
    'switching an open dictionary starts the right keyboard session',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DictionaryLookupPanel())),
      );
      final lookup = find.byType(TextField);
      void expectKeyboard(String type) {
        final requests = tester.testTextInput.log.where(
          (call) => call.method == 'TextInput.setClient',
        );
        expect(requests, isNotEmpty);
        final configuration = (requests.last.arguments as List)[1] as Map;
        expect((configuration['inputType'] as Map)['name'], type);
        expect(tester.widget<TextField>(lookup).focusNode!.hasFocus, isTrue);
      }

      await tester.tap(lookup);
      await tester.pumpAndSettle();
      expectKeyboard('TextInputType.text');

      tester.testTextInput.log.clear();
      await tester.tap(find.text('Strong’s'));
      await tester.pumpAndSettle();
      expectKeyboard('TextInputType.number');

      tester.testTextInput.log.clear();
      await tester.tap(find.text('Webster’s 1828'));
      await tester.pumpAndSettle();
      expectKeyboard('TextInputType.text');
    },
  );

  testWidgets('lookup fits a phone and opens Webster and Strong’s entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(body: DictionaryLookupPanel()),
      ),
    );
    expect(find.text('Webster’s 1828'), findsOneWidget);
    final input = find.byType(TextField);
    Future<void> enter(String query) async {
      await tester.runAsync(() async {
        final field = tester.widget<TextField>(input);
        field.controller!.text = query;
        field.onChanged!(query);
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }

    await enter('person');
    expect(find.text('person'), findsWidgets);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(ListTile, 'person'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Copy With Citation'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'person');

    await tester.tap(find.text('Strong’s'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).keyboardType, TextInputType.number);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await enter('209');
    expect(find.textContaining('G2090'), findsOneWidget);
    await enter('2097');
    expect(find.textContaining('G2097'), findsOneWidget);
    expect(find.textContaining('G2090'), findsNothing);
    await enter('H7225');
    expect(tester.widget<TextField>(input).controller!.text, '7225');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'H · Hebrew'))
          .selected,
      isTrue,
    );
    expect(find.textContaining('G2097'), findsNothing);
    expect(find.textContaining('H7225'), findsOneWidget);

    Future<void> waitFor(Finder finder) async {
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (finder.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      expect(finder, findsOneWidget);
    }

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('H7225'));
    await waitFor(find.text('Brown-Driver-Briggs'));
    final concordance = find.textContaining('Found in');
    await waitFor(concordance);
    await tester.pumpAndSettle();
    await tester.tap(concordance);
    await waitFor(find.text('Occurrences by section'));
  });
}
