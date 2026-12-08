import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/reader/presentation/viewer_search_results_panel.dart';
import 'package:studybible2/features/reader/presentation/viewer_search_dialog.dart';
import 'package:studybible2/features/reader/presentation/viewer_search_models.dart';
import 'package:studybible2/core/database/elibrary_database.dart';
import 'package:studybible2/features/library/data/elibrary_markup_repository.dart';
import 'package:studybible2/core/theme/app_settings_service.dart';
import 'package:studybible2/features/reader/data/highlight_groups_repository.dart';
import 'package:studybible2/features/reader/data/highlights_repository.dart';
import 'package:studybible2/features/reader/presentation/markup_settings_screen.dart';
import 'package:studybible2/features/reader/presentation/viewer_markup_applier.dart';
import 'package:studybible2/features/reader/presentation/viewer_passage_models.dart';
import 'package:studybible2/features/reader/presentation/viewer_range_selection.dart';
import 'package:studybible2/features/reader/presentation/viewer_top_bar.dart';
import 'package:studybible2/features/library/presentation/elibrary_highlight_color_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory root;
  late Database db;
  late int sun;
  late int blue;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('highlight_setup_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => root.path,
        );
    db = await UserDatabase.instance.database;
    await StudyBibleDatabase.instance.bible;
    final groups = HighlightGroupsRepository();
    sun = (await groups.createGroup(name: 'Test Sun', colorHex: '#F4DE45')).id;
    blue = (await groups.createGroup(
      name: 'Test Blue',
      colorHex: '#66AEEA',
    )).id;
    await HighlightsRepository().applyHighlight(
      groupId: sun,
      verseRef: 'John 11:35',
    );
  });

  setUp(() async {
    await AppSettingsService.instance.saveDefaultHighlightGroupId(sun);
  });

  tearDownAll(() async {
    await (await StudyBibleDatabase.instance.bible).close();
    await ELibraryDatabase.instance.close();
    await UserDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await root.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Widget reader({
    required bool selected,
    required ValueChanged<bool?> returned,
  }) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Column(
          children: [
            ViewerTopBar(
              bookName: 'John',
              chapter: 11,
              verse: 35,
              fontScale: 1,
              baseBibleFontSize: 16,
              onSearch: () {},
              onPaintSelection: selected ? () {} : null,
              onColorSetup: () async => returned(
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) =>
                        MarkupSettingsScreen(canApplyHighlight: selected),
                  ),
                ),
              ),
              highlightColor: Colors.amber,
              highlightName: 'Sun',
              onSavedPresentations: () {},
              onStandardTag: () {},
              onDollarTag: () {},
              onRapidTag: () {},
              activeFamily: null,
              onTopics: () {},
              onChoosePassage: () {},
            ),
            const Expanded(child: Text('Selected text')),
          ],
        ),
      ),
    ),
  );

  testWidgets(
    'Bible highlight review closes both windows and returns the verse',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1150);
      addTearDown(tester.view.reset);
      Object? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<Object>(
                    MaterialPageRoute<Object>(
                      builder: (_) => const MarkupSettingsScreen(
                        returnBibleReviewSelection: true,
                      ),
                    ),
                  );
                },
                child: const Text('Open Colors'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Colors'));
      await settle(tester);
      await tester.tap(find.byKey(ValueKey(('review-highlight-group', sun))));
      await settle(tester);
      final panel = tester.widget<ViewerSearchResultsPanel>(
        find.byType(ViewerSearchResultsPanel),
      );
      final match = panel.results.singleWhere(
        (result) =>
            result.bookName == 'John' &&
            result.chapter == 11 &&
            result.verse == 35,
      );
      expect(find.byTooltip('Move to Group'), findsOneWidget);
      await tester.tap(find.byTooltip('Move to Trash'));
      await settle(tester);
      expect(find.text('John 11:35'), findsNothing);
      await tester.tap(find.text('Undo highlight trash'));
      await settle(tester);
      expect(find.text('John 11:35'), findsOneWidget);
      await tester.tap(find.text('John 11:35'));
      await settle(tester);
      expect(find.byType(ViewerSearchDialog), findsNothing);
      expect(find.byType(MarkupSettingsScreen), findsNothing);
      expect((result as ViewerSearchSelection).blockId, match.blockId);
    },
  );

  testWidgets(
    'sample opens setup; help and backing out do not alter saved highlights',
    (tester) async {
      final before = await tester.runAsync(() => db.query('highlights'));
      bool? result;
      await tester.pumpWidget(
        reader(selected: true, returned: (value) => result = value),
      );
      await tester.tap(find.byKey(const ValueKey('viewer-highlight-color')));
      await settle(tester);
      expect(find.text('Color Setup & Management'), findsOneWidget);
      expect(find.text('Apply Highlight'), findsOneWidget);
      expect(find.textContaining('Press and hold a word'), findsNothing);
      await tester.tap(find.byTooltip('Highlighting help'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('tap Paint (the paintbrush button)'),
        findsOneWidget,
      );
      expect(find.textContaining('Default Blue'), findsOneWidget);
      expect(find.textContaining('Bible and eLibrary'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(await tester.runAsync(() => db.query('highlights')), before);
    },
  );

  testWidgets(
    'setup applies chosen group through existing range applier and preserves other highlights',
    (tester) async {
      bool? result;
      await tester.pumpWidget(
        reader(selected: true, returned: (value) => result = value),
      );
      await tester.tap(find.byKey(const ValueKey('viewer-highlight-color')));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Test Blue'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      final chooseBlue = find.byTooltip('Use as default highlight color').last;
      await tester.ensureVisible(chooseBlue);
      await tester.tap(chooseBlue);
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('setup-apply-highlight')).hitTestable(),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('setup-apply-highlight')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      await tester.runAsync(() async {
        final chosen = await AppSettingsService.instance
            .loadDefaultHighlightGroupId();
        expect(chosen, blue);
        final applied = await applyDefaultMarkup(
          groupId: chosen!,
          rangeSelection: const ViewerRangeSelection(
            startBlockId: 1,
            endBlockId: 1,
          ),
          passage: const PassageData(
            bookNumber: 43,
            bookName: 'John',
            chapter: 11,
            lines: [
              VerseLine(
                blockId: 1,
                bookNumber: 43,
                chapter: 11,
                verse: 36,
                html: '',
                text: 'Then said the Jews',
              ),
            ],
          ),
          isLineInRange: (_) => true,
          buildTokenSelections: (_) => [],
        );
        expect(applied, isTrue);
        expect(
          (await db.query(
            'highlights',
            where: 'verse_ref = ?',
            whereArgs: ['John 11:36'],
          )).single['group_id'],
          blue,
        );
        expect(
          (await db.query(
            'highlights',
            where: 'verse_ref = ?',
            whereArgs: ['John 11:35'],
          )).single['group_id'],
          sun,
        );
      });
    },
  );

  testWidgets(
    'setup without selection explains disabled paint; short screen scrolls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(568, 320);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: MarkupSettingsScreen()));
      await settle(tester);
      final apply = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Apply Highlight'),
      );
      expect(apply.onPressed, isNull);
      expect(
        find.text('Select text in the Bible first, then tap Paint.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Test Blue'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Test Blue').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> addLibraryHighlight(
    String item,
    String text, {
    String color = '#F4DE45',
    String markupType = ElibraryMarkupRepository.highlightType,
  }) async {
    await ElibraryMarkupRepository().saveHighlight(
      libraryItemId: item,
      epubHref: 'chapter.html',
      startBlockIndex: 0,
      startCharOffset: 0,
      endBlockIndex: 0,
      endCharOffset: text.length,
      refStart: item,
      refEnd: item,
      compactRef: item,
      selectedTextSnapshot: text,
      color: color,
      markupType: markupType,
    );
  }

  test(
    'review includes legacy colors and edits preserve the other ranges',
    () async {
      const item = 'older-book';
      for (final (offset, text) in [
        (0, 'Old yellow passage'),
        (30, 'Another old range'),
      ]) {
        await db.insert('elibrary_markups', {
          'library_item_id': item,
          'epub_href': 'chapter.html',
          'start_block_index': 0,
          'end_block_index': 0,
          'start_char_offset': offset,
          'end_char_offset': offset + text.length,
          'selected_text_snapshot': text,
          'markup_type': 'highlight',
          'color': 'fff4de45',
          'note_text': 'Keep this note',
          'created_at': '2026-11-01T00:00:00Z',
          'updated_at': '2026-11-01T00:00:00Z',
        });
      }
      final repo = ElibraryMarkupRepository();
      expect(
        (await repo.loadHighlightsByColor(
          '#F4DE45',
        )).where((m) => m.libraryItemId == item),
        hasLength(2),
      );
      expect(
        await repo.clearHighlightsOverlappingSelection(
          libraryItemId: item,
          epubHref: 'chapter.html',
          startBlockIndex: 0,
          startCharOffset: 0,
          endBlockIndex: 0,
          endCharOffset: 19,
        ),
        1,
      );
      final visible = (await repo.loadHighlightsByColor(
        '#F4DE45',
      )).where((m) => m.libraryItemId == item).single;
      expect(visible.selectedTextSnapshot, 'Another old range');
      expect(visible.noteText, 'Keep this note');
      expect(
        (await repo.loadMarkupsBySectionForItem(item)).values.single,
        hasLength(1),
      );
    },
  );

  testWidgets(
    'eLibrary group picker and setup eye review matching passages across books',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1150);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await addLibraryHighlight('first-book', 'A matching eLibrary passage');
        await addLibraryHighlight('second-book', 'Another matching passage');
        await addLibraryHighlight(
          'blue-book',
          'Blue passage',
          color: '#66AEEA',
        );
        await addLibraryHighlight(
          'underlined-book',
          'Underlined only',
          markupType: ElibraryMarkupRepository.underlineType,
        );
      });
      bool? result;
      String? appliedColor;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showElibraryHighlightGroupPicker(
                      context,
                      referenceLabel: 'Waggoner on Romans',
                      onApply: (color) async {
                        appliedColor = color;
                      },
                    ),
                child: const Text('Highlight selection'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Highlight selection'));
      await settle(tester);
      expect(find.text('Apply Highlight'), findsOneWidget);
      expect(find.text('Highlight Group'), findsOneWidget);
      await tester.tap(find.text('Browse Group'));
      await settle(tester);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Highlight Color'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ViewerSearchDialog),
          matching: find.text('Test Sun'),
        ),
        findsOneWidget,
      );
      expect(find.text('A matching eLibrary passage'), findsOneWidget);
      expect(find.text('Another matching passage'), findsOneWidget);
      expect(find.text('Blue passage'), findsNothing);
      expect(find.text('Underlined only'), findsNothing);
      await tester.tap(find.text('Bible'));
      await settle(tester);
      final bibleMatches = tester
          .widget<ViewerSearchResultsPanel>(
            find.byType(ViewerSearchResultsPanel),
          )
          .results;
      expect(
        bibleMatches.any(
          (match) =>
              match.bookName == 'John' &&
              match.chapter == 11 &&
              match.verse == 35,
        ),
        isTrue,
      );
      await tester.tap(find.text('eLibrary'));
      await settle(tester);
      expect(find.text('A matching eLibrary passage'), findsOneWidget);
      await tester.tap(find.byTooltip('Close Search'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit Groups'));
      await settle(tester);
      expect(find.text('Color Setup & Management'), findsOneWidget);
      final blueEye = find.byKey(ValueKey(('review-highlight-group', blue)));
      expect(blueEye, findsOneWidget);
      await tester.tap(blueEye);
      await settle(tester);
      expect(find.text('Search'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ViewerSearchDialog),
          matching: find.text('Test Blue'),
        ),
        findsOneWidget,
      );
      expect(find.text('Blue passage'), findsOneWidget);
      final blueMarkup = find.widgetWithText(ListTile, 'Blue passage');
      await tester.tap(
        find.descendant(
          of: blueMarkup,
          matching: find.byTooltip('Move to Trash'),
        ),
      );
      await settle(tester);
      expect(find.text('Blue passage'), findsNothing);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('Blue passage'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: blueMarkup,
          matching: find.byTooltip('Move to Group'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SimpleDialogOption, 'Test Sun'));
      await settle(tester);
      expect(find.text('Blue passage'), findsNothing);
      final moved = await tester.runAsync(
        () => ElibraryMarkupRepository().loadHighlightsByColor('#F4DE45'),
      );
      expect(
        moved!.any((mark) => mark.selectedTextSnapshot == 'Blue passage'),
        isTrue,
      );
      await tester.tap(find.byTooltip('Close Search'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await settle(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(appliedColor, isNull);
      await tester.tap(find.text('Highlight selection'));
      await settle(tester);
      await tester.tap(find.text('Apply'));
      await settle(tester);
      expect(result, isTrue);
      expect(appliedColor, '#F4DE45');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'blank group names use the color and renaming keeps its identity',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1150);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: MarkupSettingsScreen()));
      await settle(tester);
      await tester.tap(find.byTooltip('Blue'));
      await tester.pump();
      expect(find.text('Default Blue'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await settle(tester);
      final groups = HighlightGroupsRepository();
      final original = await tester.runAsync(
        () async => (await groups.loadGroups()).singleWhere(
          (group) => group.name == 'Default Blue',
        ),
      );
      expect(original?.colorHex, '#66AEEA');
      await tester.runAsync(
        () => HighlightsRepository().applyHighlight(
          groupId: original!.id,
          verseRef: 'Acts 1:1',
        ),
      );
      final rename = find.byTooltip('Rename highlight group').at(2);
      await tester.scrollUntilVisible(
        rename,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(rename);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Study Notes');
      await tester.tap(find.text('Save'));
      await settle(tester);
      final renamed = await tester.runAsync(
        () async => (await groups.loadGroups()).singleWhere(
          (group) => group.name == 'Study Notes',
        ),
      );
      expect(renamed?.id, original?.id);
      expect(renamed?.colorHex, original?.colorHex);
      final references = await tester.runAsync(
        () => groups.loadVerseRefsForGroup(renamed!.id),
      );
      expect(references, ['Acts 1:1']);
    },
  );
}
