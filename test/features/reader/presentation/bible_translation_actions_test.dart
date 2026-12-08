import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/reader/presentation/bible_translation_actions.dart';
import 'package:studybible2/features/reader/presentation/viewer_passage_models.dart';

const verse37 = VerseLine(
  blockId: 37,
  bookNumber: 44,
  chapter: 8,
  verse: 37,
  html: '',
  text: 'KJV verse 37',
);
const verse38 = VerseLine(
  blockId: 38,
  bookNumber: 44,
  chapter: 8,
  verse: 38,
  html: '',
  text: 'KJV verse 38',
);

void main() {
  test(
    'an omitted ASV verse keeps its reference and leaves copying aligned',
    () {
      final range = BibleTranslationRange(
        bookName: 'Acts',
        edition: 'ASV',
        lines: [verse37, verse38],
        words: ['', 'Selected ASV wording'],
      );

      expect(range.refs, ['Acts 8:37', 'Acts 8:38']);
      expect(range.citation, 'Acts 8:37–38 (ASV)');
      expect(range.numberedText, '38 Selected ASV wording');
      expect(range.text, 'Selected ASV wording');
    },
  );

  testWidgets('a missing ASV verse still has reference-based actions', (
    tester,
  ) async {
    final range = BibleTranslationRange(
      bookName: 'Acts',
      edition: 'ASV',
      lines: [verse37],
      words: [''],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => range.showActions(
                context,
                fontScale: 1,
                allowPromises: true,
                allowPlayback: false,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Acts 8:37 (ASV)'), findsNWidgets(2));
    expect(find.text('No verse text in this edition.'), findsOneWidget);
    expect(find.text('Highlight Verses'), findsOneWidget);
    expect(find.text('Add Study Note'), findsOneWidget);
    expect(find.text('Add # Tag'), findsOneWidget);
    expect(find.text('Copy With Citation'), findsNothing);
  });
}
