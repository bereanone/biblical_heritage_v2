import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/library_book_reader_screen.dart';
import 'package:studybible2/features/reader/data/commentary_research_library_service.dart';

void main() {
  const sections = [
    LibraryBookSection(
      entryName: 'daniel.xhtml',
      title: 'Daniel chapter one',
      paragraphs: ['Original paragraph.'],
      blocks: [],
      spineIndex: 3,
    ),
  ];
  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets(
      'legacy Contents offers an optional inline cover on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        Object? selected;
        Future<void> open(bool hasCover) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      selected = await showModalBottomSheet<Object?>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => libraryLegacyContentsForTesting(
                          hasCover: hasCover,
                          sections: sections,
                        ),
                      );
                    },
                    child: const Text('Open contents'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open contents'));
          await tester.pumpAndSettle();
        }

        await open(true);
        expect(find.text('Cover'), findsOneWidget);
        expect(find.text('Continue reading'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Cover')).dy,
          lessThan(tester.getTopLeft(find.text('Daniel chapter one')).dy),
        );
        await tester.tap(find.text('Cover'));
        await tester.pumpAndSettle();
        expect(selected.toString(), '_ContentsPopupAction.cover');
        expect(find.text('Cover'), findsNothing);
        await tester.tap(find.text('Open contents'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Daniel chapter one'));
        await tester.pumpAndSettle();
        expect(
          selected,
          0,
          reason: 'Cover must not shift source section indexes.',
        );
        await open(false);
        expect(find.text('Cover'), findsNothing);
        expect(find.text('Daniel chapter one'), findsOneWidget);
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
