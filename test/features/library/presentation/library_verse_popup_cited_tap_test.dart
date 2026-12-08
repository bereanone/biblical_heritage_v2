import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/library_verse_popup.dart';

const _cited = LibraryPopupVerse(
  LibraryVerseTarget(1, 4, 26),
  'Genesis 4:26',
  'Then began men to call upon the name of the LORD',
  blockId: 126,
);

Offset _textPoint(WidgetTester tester, String text, int inset) {
  final editable = tester.state<EditableTextState>(find.byType(EditableText));
  final render = editable.renderEditable;
  final start = editable.currentTextEditingValue.text.indexOf(text);
  expect(start, isNonNegative);
  return render.localToGlobal(
    render.getLocalRectForCaret(TextPosition(offset: start + inset)).center +
        const Offset(2, 0),
  );
}

Widget _popup({
  required bool openOnTap,
  required ValueChanged<LibraryPopupVerse> onOpen,
}) => MaterialApp(
  theme: ThemeData(platform: TargetPlatform.macOS),
  home: Scaffold(
    body: LibraryVersePopup(
      citation: 'Gen. 4:26',
      loader: (_) async => const [_cited],
      contextLoader: (_) async => const [_cited],
      openCitedVerseOnTap: openOnTap,
      onOpenBibleVerse: onOpen,
    ),
  ),
);

void main() {
  testWidgets('a cited verse opens on a second tap when the caller opts in', (
    tester,
  ) async {
    LibraryPopupVerse? opened;
    await tester.pumpWidget(
      _popup(openOnTap: true, onOpen: (verse) => opened = verse),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show Bible context'), findsOneWidget);
    await tester.tapAt(
      _textPoint(tester, 'call upon the name', 6),
      kind: PointerDeviceKind.mouse,
    );
    expect(opened?.blockId, 126);
    expect(opened?.label, 'Genesis 4:26');
  });

  testWidgets('a mouse drag over a cited verse selects instead of opening', (
    tester,
  ) async {
    LibraryPopupVerse? opened;
    await tester.pumpWidget(
      _popup(openOnTap: true, onOpen: (verse) => opened = verse),
    );
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      _textPoint(tester, 'call upon the name', 1),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(_textPoint(tester, 'call upon the name', 14));
    await drag.up();
    await tester.pump();
    expect(opened, isNull);
  });

  testWidgets('without the opt-in, cited verses still need the context view', (
    tester,
  ) async {
    LibraryPopupVerse? opened;
    await tester.pumpWidget(
      _popup(openOnTap: false, onOpen: (verse) => opened = verse),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      _textPoint(tester, 'call upon the name', 6),
      kind: PointerDeviceKind.mouse,
    );
    expect(opened, isNull);
  });

  testWidgets(
    'showLibraryVersePopup closes the popup and then opens the verse',
    (tester) async {
      LibraryPopupVerse? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLibraryVersePopup(
                context,
                'Genesis 4:26',
                1,
                openCitedVerseOnTap: true,
                onOpenBibleVerse: (verse) async => opened = verse,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      // The default loader needs the installed Bible, so only check plumbing:
      // the opt-in reaches the popup widget.
      await tester.tap(find.text('open'));
      await tester.pump();
      final popup = tester.widget<LibraryVersePopup>(
        find.byType(LibraryVersePopup),
      );
      expect(popup.openCitedVerseOnTap, isTrue);
      popup.onOpenBibleVerse!(_cited);
      await tester.pumpAndSettle();
      expect(find.byType(LibraryVersePopup), findsNothing);
      expect(opened?.blockId, 126);
    },
  );
}
