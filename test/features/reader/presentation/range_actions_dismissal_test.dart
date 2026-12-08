import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/library_book_reader_selection_menu.dart';
import 'package:studybible2/features/reader/presentation/viewer_range_actions_sheet.dart';

void main() {
  for (final library in [false, true]) {
    testWidgets(
      '${library ? 'eLibrary and Quarterly' : 'Bible'} range actions dismiss beside and above the sheet',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 900);
        addTearDown(tester.view.reset);
        Object? result = 'Not closed';
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () async {
                      result = library
                          ? await showLibrarySelectionRangeActionsSheet(
                              context,
                              payload:
                                  const LibrarySelectionRangeActionsPayload(
                                    referenceLabel: 'John 1:1',
                                    previewText: 'In the beginning',
                                    enableClearMarkup: false,
                                  ),
                              fontScale: 1,
                            )
                          : await showViewerRangeActionsSheet(
                              context,
                              payload: const ViewerRangeActionsPayload(
                                label: 'John 1:1',
                                previewText: 'In the beginning',
                                startLabel: 'John 1:1',
                                endLabel: 'John 1:1',
                              ),
                              fontScale: 1,
                            );
                    },
                    child: const Text('Open range'),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final tap in [const Offset(24, 864), const Offset(640, 32)]) {
          result = 'Not closed';
          await tester.tap(find.text('Open range'));
          await tester.pumpAndSettle();
          expect(find.text('Range Actions'), findsOneWidget);
          await tester.tap(find.text('Range Actions'));
          await tester.pumpAndSettle();
          expect(find.text('Range Actions'), findsOneWidget);
          await tester.tapAt(tap);
          await tester.pumpAndSettle();
          expect(find.text('Range Actions'), findsNothing);
          expect(result, isNull);
        }
      },
    );
  }
}
