import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/reader/presentation/tag_dialog_hash_tab.dart';
import 'package:studybible2/features/reader/presentation/tag_dialog_models.dart';
import 'package:studybible2/features/reader/presentation/tag_quick_apply_helper.dart';

Widget tab(
  List<HashTagSummary> summaries,
  ValueChanged<HashTagSummary> onOpen, {
  String? categoryFilter,
  VoidCallback? onToggleFilter,
  VoidCallback? onAddNote,
}) {
  return MaterialApp(
    home: Scaffold(
      body: TagDialogHashTab(
        tagSymbol: '#',
        fontScale: 1,
        loading: false,
        groupedSummaries: [
          MapEntry<String?, List<HashTagSummary>>(null, summaries),
        ],
        searchSummaries: summaries,
        tagController: TextEditingController(),
        categoryController: TextEditingController(),
        searchController: TextEditingController(),
        selectedCategory: null,
        categoryOptions: const [],
        categoryFilter: categoryFilter,
        sortMode: TagSortMode.categoryAlpha,
        working: false,
        onTagSubmitted: (_) async {},
        onApplySelection: () {},
        onCategoryChanged: (_) {},
        onToggleSelectedCategoryBrowseFilter: onToggleFilter ?? () {},
        onResetBrowseState: () {},
        onSearchSelected: (_) async {},
        onSortModeChanged: (_) {},
        onOpenSummaryDetails: onOpen,
        onAddNote: onAddNote,
      ),
    ),
  );
}

void main() {
  testWidgets(
    'tag entry requests ordinary keyboard input without password restrictions',
    (tester) async {
      await tester.pumpWidget(tab(const [], (_) {}));
      final field = find.byType(TextField).first;
      await tester.showKeyboard(field);
      final clients = tester.testTextInput.log
          .where((call) => call.method == 'TextInput.setClient')
          .toList();
      expect(clients, isNotEmpty);
      final configuration = (clients.last.arguments as List)[1] as Map;
      expect((configuration['inputType'] as Map)['name'], 'TextInputType.text');
      expect(
        configuration['enableSuggestions'],
        isTrue,
        reason:
            'Flutter adds Android visible-password flags when suggestions are disabled',
      );
      expect(configuration['obscureText'], isFalse);
      expect(configuration['autocorrect'], isFalse);
      await tester.enterText(field, 'spoken tag name');
      expect(
        tester.widget<TextField>(field).controller!.text,
        'spoken tag name',
      );
    },
  );
  testWidgets('empty hashtag exposes Add note on a phone-sized screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var opened = 0;
    await tester.pumpWidget(tab(const [], (_) {}, onAddNote: () => opened++));
    final addNote = find.byKey(const Key('tag_add_note'));
    final tagVerse = find.widgetWithText(FilledButton, 'Tag\nVerse');
    expect(addNote.hitTestable(), findsOneWidget);
    expect(tagVerse.hitTestable(), findsOneWidget);
    final noteRect = tester.getRect(addNote);
    final verseRect = tester.getRect(tagVerse);
    expect(noteRect.top, verseRect.top);
    expect(noteRect.height, verseRect.height);
    expect(noteRect.left - verseRect.right, closeTo(8, .01));
    expect(
      noteRect.top,
      greaterThan(tester.getRect(find.byType(TextField).first).bottom),
    );
    await tester.tap(find.byKey(const Key('tag_add_note')));
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'folder filter states and toggle are visible on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var toggles = 0;
      await tester.pumpWidget(
        tab(const [], (_) {}, onToggleFilter: () => toggles++),
      );
      expect(find.text('Folder filter: OFF'), findsOneWidget);
      expect(find.text('Showing all folders'), findsOneWidget);
      await tester.tap(find.byType(SwitchListTile));
      expect(toggles, 1);
      await tester.pumpWidget(tab(const [], (_) {}, categoryFilter: 'Sabbath'));
      expect(find.text('Folder filter: ON'), findsOneWidget);
      expect(find.text('Showing only the selected folder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('every tag row offers Listen next to Open verses', (
    tester,
  ) async {
    await tester.pumpWidget(
      tab(const [
        HashTagSummary(tag: '#faith', count: 3),
        HashTagSummary(tag: '#hope', count: 0),
      ], (_) {}),
    );
    expect(find.byTooltip('Listen to this tag'), findsNWidgets(2));
    expect(find.byTooltip('Open verses'), findsNWidgets(2));
  });

  testWidgets('an empty tag cannot be played; a populated one can', (
    tester,
  ) async {
    await tester.pumpWidget(
      tab(const [
        HashTagSummary(tag: '#faith', count: 3),
        HashTagSummary(tag: '#hope', count: 0),
      ], (_) {}),
    );
    final buttons = tester
        .widgetList<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.headphones_rounded),
            matching: find.byType(IconButton),
          ),
        )
        .toList();
    expect(buttons.map((b) => b.onPressed != null), [true, false]);
  });

  testWidgets('Open verses still opens the detail view', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      tab(const [
        HashTagSummary(tag: '#faith', count: 3),
      ], (s) => opened.add(s.tag)),
    );
    await tester.tap(find.byTooltip('Open verses'));
    expect(opened, ['#faith']);
  });
}
