import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/reader/presentation/viewer_range_actions_sheet.dart';

void main() {
  testWidgets(
    'Bible retains range tools including Extend Range from the reference menu',
    (tester) async {
      ViewerRangeAction? chosen;
      var audioEnabled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await showViewerRangeActionsSheet(
                    context,
                    payload: const ViewerRangeActionsPayload(
                      label: '2 Corinthians 4:10',
                      previewText: 'of the Lord',
                      startLabel: '2 Corinthians 4:10',
                      endLabel: '2 Corinthians 4:10',
                    ),
                    fontScale: 1,
                    allowPromises: true,
                    allowPlayback: audioEnabled,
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
      expect(find.text('Play from here'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      audioEnabled = true;
      final actions = {
        'Play from here': ViewerRangeAction.playFromHere,
        'Add to promise lists': ViewerRangeAction.addToPromises,
        'Copy No Citation': ViewerRangeAction.copyNoCitation,
        'Copy With Citation': ViewerRangeAction.copyWithCitation,
        'Highlight': ViewerRangeAction.highlight,
        'Clear Markup': ViewerRangeAction.clearMarkup,
        'Add # Tag': ViewerRangeAction.addHashTag,
        'Choose # Tag': ViewerRangeAction.addDollarTag,
        'View # Tags': ViewerRangeAction.viewTags,
        'Add to Memory': ViewerRangeAction.addToMemory,
        'Extend Range': ViewerRangeAction.extendRange,
        'Reset Range': ViewerRangeAction.resetRange,
      };
      for (final action in actions.entries) {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.text("Strong's"), findsNothing);
        expect(find.textContaining('Press and hold a word'), findsNothing);
        await tester.tap(find.byTooltip('Selection help'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Press and hold a word'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(action.key),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.widgetWithText(OutlinedButton, action.key),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(action.key));
        await tester.pumpAndSettle();
        expect(chosen, action.value);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
