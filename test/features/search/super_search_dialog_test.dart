import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/library/data/library_catalog_service.dart';
import 'package:studybible2/features/library/data/library_search_navigation_target.dart';
import 'package:studybible2/features/search/super_search_dialog.dart';

const verse = PassageSearchResult(
  blockId: 123,
  bookNumber: 48,
  bookName: 'Galatians',
  chapter: 1,
  verse: 9,
  text: 'If any man preach any other gospel unto you',
);
const target = LibrarySearchNavigationTarget(
  libraryItemId: 'commentary',
  textBlockId: 42,
  href: 'galatians.xhtml',
  paragraphIndex: 7,
  canonicalBlockId: 'paragraph-seven',
);
final commentary = LibraryCatalogSearchResult(
  item: LibraryCatalogItem.fromRow({
    'id': 'commentary',
    'title': 'Commentary on Galatians',
  }),
  snippet: 'They preached any other gospel.',
  locationText: 'Galatians 1 · Paragraph 7',
  score: 1,
  target: target,
);
final book = LibraryCatalogSearchResult(
  item: LibraryCatalogItem.fromRow({
    'id': 'book',
    'title': 'A Study of the Gospel',
  }),
  snippet: 'Could there be any other gospel?',
  locationText: 'Chapter 2 · Paragraph 10',
  score: 2,
);

void main() {
  for (final mode in AppThemeMode.values) {
    testWidgets('one query and both destinations work in ${mode.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final queries = <String>[];
      PassageSearchResult? selectedVerse;
      LibrarySearchNavigationTarget? selectedTarget;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(mode),
          home: Scaffold(
            body: SuperSearchDialog(
              searchBible: (query, limit) async {
                queries.add(query);
                return const PassageSearchResponse(
                  results: [verse],
                  totalCount: 1,
                );
              },
              searchLibrary: (query, limit) async {
                queries.add(query);
                return [commentary, book];
              },
              openVerse: (hit) async => selectedVerse = hit,
              openLibrary: (hit, query) async =>
                  selectedTarget = hit.targetForQuery(query),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '“any other gospel”');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries, ['"any other gospel"', '"any other gospel"']);
      expect(find.text('Galatians 1:9'), findsOneWidget);
      expect(find.text('Commentary on Galatians'), findsOneWidget);
      await tester.tap(find.text('Galatians 1:9'));
      await tester.pumpAndSettle();
      expect(selectedVerse?.blockId, 123);
      await tester.tap(find.widgetWithText(ChoiceChip, 'eLibrary'));
      await tester.pumpAndSettle();
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'eLibrary'),
      );
      final scheme = buildAppTheme(mode).colorScheme;
      expect(chip.selectedColor, scheme.primary);
      expect(chip.labelStyle?.color, scheme.onPrimary);
      expect(find.text('Galatians 1:9'), findsNothing);
      expect(find.text('A Study of the Gospel'), findsOneWidget);
      await tester.tap(find.text('Commentary on Galatians'));
      await tester.pumpAndSettle();
      expect(selectedTarget?.canonicalBlockId, 'paragraph-seven');
      expect(selectedTarget?.query, '"any other gospel"');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'late responses stay behind the latest search and errors stay local',
    (tester) async {
      final slowLibrary = Completer<List<LibraryCatalogSearchResult>>();
      final currentLibrary = Completer<List<LibraryCatalogSearchResult>>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SuperSearchDialog(
              searchBible: (query, limit) async =>
                  const PassageSearchResponse(results: [verse], totalCount: 1),
              searchLibrary: (query, limit) => query.contains('old')
                  ? slowLibrary.future
                  : currentLibrary.future,
              openVerse: (_) async {},
              openLibrary: (_, _) async {},
            ),
          ),
        ),
      );
      Future<void> submit(String query) async {
        await tester.enterText(find.byType(TextField), query);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pump();
      }

      await submit('old');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Bible'));
      await tester.pump();
      await submit('gospel');
      slowLibrary.complete([commentary]);
      currentLibrary.completeError(StateError('library unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('Galatians 1:9'), findsOneWidget);
      expect(find.text('Commentary on Galatians'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'eLibrary'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not search this source. Try searching again.'),
        findsOneWidget,
      );
      expect(find.text('Commentary on Galatians'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
