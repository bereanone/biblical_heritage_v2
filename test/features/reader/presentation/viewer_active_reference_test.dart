import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/reader/presentation/bible_visible_location_controller.dart';
import 'package:studybible2/features/reader/presentation/viewer_passage_models.dart';
import 'package:studybible2/features/reader/presentation/viewer_selection_style.dart';
import 'package:studybible2/features/reader/presentation/viewer_top_bar.dart';
import 'package:studybible2/features/reader/presentation/viewer_verse_line.dart';

void main() {
  testWidgets(
    'Acts 5 active row tracks the reference through scroll and audio',
    (tester) async {
      const verse30 = BibleVisibleLocation(
        blockId: 30,
        bookNumber: 44,
        chapter: 5,
        verse: 30,
      );
      const verse31 = BibleVisibleLocation(
        blockId: 31,
        bookNumber: 44,
        chapter: 5,
        verse: 31,
      );
      final live = BibleLiveReferenceController();
      addTearDown(live.dispose);
      BibleReaderLocation? pickerLocation;
      void noop() {}

      Widget reader({BibleVisibleLocation? playback}) => MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(
            children: [
              ValueListenableBuilder<BibleVisibleLocation?>(
                valueListenable: live,
                builder: (_, location, _) {
                  final active = resolveBibleReaderLocation(
                    visibleLocation: location,
                    fallbackLocation: verse31,
                    playbackLocation: playback,
                    bookNamesByNumber: const {44: 'Acts'},
                  );
                  return ViewerTopBar(
                    roundedToolbar: true,
                    bookName: active.bookName,
                    chapter: active.chapter,
                    verse: active.verse,
                    fontScale: 1,
                    baseBibleFontSize: 16,
                    onSearch: noop,
                    onSavedPresentations: noop,
                    onStandardTag: noop,
                    onDollarTag: noop,
                    onRapidTag: noop,
                    activeFamily: null,
                    onTopics: noop,
                    onChoosePassage: () => pickerLocation = active,
                  );
                },
              ),
              for (final location in [verse30, verse31])
                ViewerVerseLine(
                  key: ValueKey(location.verse),
                  line: VerseLine(
                    blockId: location.blockId,
                    bookNumber: location.bookNumber,
                    chapter: location.chapter,
                    verse: location.verse,
                    html: '<w>Scripture</w>',
                    text: 'Scripture',
                  ),
                  style: const TextStyle(fontSize: 16),
                  // Keep the old scroll target on 31 throughout this test.
                  isSelected: location == verse31,
                  liveLocation: live,
                  playbackLocation: playback,
                  onTap: () => live.updateSelected(location),
                ),
            ],
          ),
        ),
      );

      Color? background(int verse) {
        final row = find.byKey(ValueKey(verse));
        final widget = tester.widget<AnimatedContainer>(
          find.descendant(of: row, matching: find.byType(AnimatedContainer)),
        );
        return (widget.decoration! as BoxDecoration).color;
      }

      void expectReference(int verse) {
        expect(find.text('Acts 5:$verse'), findsOneWidget);
        final context = tester.element(find.byKey(ValueKey(verse)));
        expect(background(verse), viewerSelectedVerseColor(context));
        expect(background(verse == 30 ? 31 : 30), Colors.transparent);
      }

      live.updateSelected(verse31);
      await tester.pumpWidget(reader());
      expectReference(31);
      live.updateCentered(verse31);
      live.updateCentered(verse30);
      await tester.pump();
      expectReference(30);
      await tester.tap(find.byKey(const ValueKey('viewer-reference-control')));
      expect(pickerLocation?.verse, 30);

      await tester.pumpWidget(reader(playback: verse31));
      expectReference(31);
      await tester.tap(find.byKey(const ValueKey('viewer-reference-control')));
      expect(pickerLocation?.verse, 31);

      await tester.pumpWidget(reader());
      expectReference(30);
    },
  );
}
