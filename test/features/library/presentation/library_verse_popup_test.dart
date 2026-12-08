import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/presentation/library_verse_popup.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/core/theme/app_settings_service.dart';

void main() {
  testWidgets('a mouse drag across verses opens range actions on a tap', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.macOS),
        home: Scaffold(
          body: LibraryVersePopup(
            citation: 'John 3:16–17',
            loader: (_) async => const [
              LibraryPopupVerse(
                LibraryVerseTarget(43, 3, 16),
                'John 3:16',
                'First selected verse',
              ),
              LibraryPopupVerse(
                LibraryVerseTarget(43, 3, 17),
                'John 3:17',
                'Second selected verse',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    final render = editable.renderEditable;
    final full = editable.currentTextEditingValue.text;
    Offset at(int offset) => render.localToGlobal(
      render.getLocalRectForCaret(TextPosition(offset: offset)).center,
    );
    final start = full.indexOf('selected verse');
    final end = full.indexOf('Second selected') + 'Second selected'.length;
    final mouse = await tester.startGesture(
      at(start),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(at(end));
    await mouse.up();
    await tester.pump();
    await tester.tapAt(at(start + 4), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('Range Actions'), findsOneWidget);
    await tester.tap(find.text('Copy With Citation'));
    await tester.pumpAndSettle();
    expect(copied, contains('selected verse\n\nJohn 3:17\nSecond selected'));
    expect(copied, endsWith('John 3:16–17 (KJV)'));
  });

  test(
    'CIS note stays linked on the baseline and its counter is invisible',
    () {
      final recognizer = TapGestureRecognizer();
      addTearDown(recognizer.dispose);
      const formatted = LibraryFormattedContent(
        nodes: [
          {'type': 'text', 'text': 'offer. '},
          {
            'type': 'text',
            'text': '753',
            'marks': ['superscript'],
            'relative_font_scale': 0.7,
            'link': 'footnotes.xhtml#footnote753',
            'link_kind': 'internal',
          },
          {'type': 'text', 'text': '12'},
        ],
      );
      final block = LibraryDocumentBlock(
        id: 'note-example',
        libraryItemId:
            'library_item_research_pioneer_stephen_nelson_haskell_CIS',
        sectionId: 'chapter-49',
        displayOrder: 0,
        blockType: LibraryDocumentBlockType.paragraph,
        plainText: 'offer. 75312',
        formattedContent: formatted.toJson(),
        contentHash: '',
      );
      final spans = canonicalInlineTextSpans(
        block: block,
        formatted: formatted,
        bodyStyle: const TextStyle(fontSize: 20),
        referenceStyle: const TextStyle(),
        showReferenceCode: false,
        linkRecognizer: (_) => recognizer,
      ).cast<TextSpan>();
      final marker = spans.singleWhere((span) => span.text == '753');
      final counter = spans.singleWhere((span) => span.text == '12');
      expect(marker.recognizer, recognizer);
      expect(marker.style?.fontFeatures, isNull);
      expect(marker.style?.fontSize, 14);
      expect(counter.style?.fontSize, 0);
      expect(counter.semanticsLabel, '');
      expect(
        TextSpan(children: spans).toPlainText(includeSemanticsLabels: false),
        block.plainText,
      );
    },
  );

  test(
    'margin-note Scripture citations become tappable without changing text',
    () {
      final recognizer = TapGestureRecognizer();
      addTearDown(recognizer.dispose);
      const text = '1 Sam. 10:5-12; 19:23, 24.';
      final spans = canonicalMarginNoteTextSpans(
        text: text,
        bodyStyle: const TextStyle(),
        linkStyle: const TextStyle(decoration: TextDecoration.underline),
        linkRecognizer: (_) => recognizer,
        citationResolves: (_, _) => true,
      );
      expect(TextSpan(children: spans).toPlainText(), text);
      expect(
        spans.whereType<TextSpan>().where((span) => span.recognizer != null),
        isNotEmpty,
      );
    },
  );

  testWidgets(
    'popup can show surrounding context and still tags cited verses',
    (tester) async {
      var tagged = <LibraryPopupVerse>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryVersePopup(
              citation: 'Isaiah 28:10',
              loader: (_) async => const [
                LibraryPopupVerse(
                  LibraryVerseTarget(23, 28, 10),
                  'Isaiah 28:10',
                  'Cited verse',
                ),
              ],
              contextLoader: (_) async => const [
                LibraryPopupVerse(
                  LibraryVerseTarget(23, 28, 9),
                  'Isaiah 28:9',
                  'Previous context',
                ),
                LibraryPopupVerse(
                  LibraryVerseTarget(23, 28, 10),
                  'Isaiah 28:10',
                  'Cited verse',
                ),
                LibraryPopupVerse(
                  LibraryVerseTarget(23, 28, 11),
                  'Isaiah 28:11',
                  'Following context',
                ),
              ],
              tagger: (verses) async {
                tagged = verses;
                return 'Tagged cited verse';
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Previous context'), findsNothing);
      await tester.tap(find.text('Show Bible context'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Previous context'), findsOneWidget);
      expect(find.textContaining('Following context'), findsOneWidget);
      await tester.tap(find.byTooltip('Add to active hashtag'));
      await tester.pumpAndSettle();
      expect(tagged.map((verse) => verse.label), ['Isaiah 28:10']);
      await tester.tap(find.text('Show cited verses'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Previous context'), findsNothing);
    },
  );

  testWidgets(
    'a context verse tap opens that verse and dragging still selects text',
    (tester) async {
      LibraryPopupVerse? opened;
      const cited = LibraryPopupVerse(
        LibraryVerseTarget(43, 3, 16),
        'John 3:16',
        'The verse cited in the lesson',
        blockId: 16,
      );
      const nearby = LibraryPopupVerse(
        LibraryVerseTarget(43, 3, 17),
        'John 3:17',
        'The neighboring verse in context',
        blockId: 17,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.macOS),
          home: Scaffold(
            body: LibraryVersePopup(
              citation: cited.label,
              loader: (_) async => const [cited],
              contextLoader: (_) async => const [cited, nearby],
              onOpenBibleVerse: (verse) => opened = verse,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Offset at(String text, int inset) {
        final editable = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        final render = editable.renderEditable;
        final start = editable.currentTextEditingValue.text.indexOf(text);
        assert(start >= 0);
        return render.localToGlobal(
          render
                  .getLocalRectForCaret(TextPosition(offset: start + inset))
                  .center +
              const Offset(2, 0),
        );
      }

      await tester.tapAt(
        at('cited in the lesson', 5),
        kind: PointerDeviceKind.mouse,
      );
      expect(opened, isNull);
      await tester.tap(find.text('Show Bible context'));
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        at('neighboring verse', 1),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveTo(at('neighboring verse', 13));
      await drag.up();
      await tester.pump();
      expect(opened, isNull);
      await tester.tapAt(
        at('neighboring verse', 7),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Range Actions'), findsOneWidget);
      expect(opened, isNull);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tapAt(
        at('verse in context', 12),
        kind: PointerDeviceKind.mouse,
      );
      expect(opened?.blockId, 17);
      expect(opened?.label, 'John 3:17');
    },
  );

  testWidgets(
    'long chapter keeps action and back arrow visible at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => LibraryVersePopup(
                    citation: 'Leviticus 16',
                    loader: (_) async => List.generate(
                      34,
                      (i) => LibraryPopupVerse(
                        LibraryVerseTarget(3, 16, i + 1),
                        'Leviticus 16:${i + 1}',
                        'Chapter verse text. ' * 12,
                      ),
                    ),
                  ),
                ),
                child: const Text('Open chapter'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open chapter'));
      await tester.pumpAndSettle();
      final button = find.text('Add to default hashtag');
      final arrow = find.byTooltip('Close verse popup');
      final beforeButton = tester.getRect(button);
      final beforeArrow = tester.getRect(arrow);
      await tester.drag(
        find.byKey(const ValueKey('library-popup-verses')),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(button), beforeButton);
      expect(tester.getRect(arrow), beforeArrow);
      expect(button.hitTestable(), findsOneWidget);
      expect(arrow.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(arrow);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('Open chapter'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
  testWidgets(
    'popup and labeled action follow day, sepia, night and theme changes',
    (tester) async {
      final themes = [
        buildAppTheme(
          AppThemeMode.sepia,
          settings: const AppVisualSettings(
            backgroundColor: Colors.white,
            textColor: Colors.black,
            appBarColor: Colors.white,
            bottomBarColor: Colors.white,
            accentColor: Color(0xFF2455A0),
            viewerFontScale: 1,
          ),
        ),
        buildAppTheme(
          AppThemeMode.sepia,
          settings: AppSettingsService.instance.presetForMode(
            AppThemeMode.sepia,
          ),
        ),
        buildAppTheme(
          AppThemeMode.night,
          settings: AppSettingsService.instance.presetForMode(
            AppThemeMode.night,
          ),
        ),
      ];
      for (final theme in [...themes, themes[1]]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: LibraryVersePopup(
                citation: 'Psalm 139:7',
                loader: (_) async => const [
                  LibraryPopupVerse(
                    LibraryVerseTarget(19, 139, 7),
                    'Psalms 139:7',
                    'Whither shall I go from thy spirit?',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
          theme.colorScheme.surface,
        );
        expect(
          tester
              .widget<SelectableText>(find.byType(SelectableText))
              .style!
              .color,
          theme.colorScheme.onSurface,
        );
        final material = tester.widget<Material>(
          find
              .ancestor(
                of: find.text('Add to default hashtag'),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.color, theme.colorScheme.primary);
        final textContext = tester.element(find.text('Add to default hashtag'));
        expect(
          DefaultTextStyle.of(textContext).style.color,
          theme.colorScheme.onPrimary,
        );
      }
    },
  );
  test(
    'reader allows verse popup links without allowing arbitrary external links',
    () {
      expect(
        canonicalReaderSupportsLink(
          'chapter.xhtml',
          'studybible-citation:John%203%3A16',
        ),
        isTrue,
      );
      expect(canonicalReaderSupportsLink('chapter.xhtml', '#verse'), isTrue);
      expect(
        canonicalReaderSupportsLink('chapter.xhtml', 'https://example.com'),
        isFalse,
      );
      expect(
        canonicalReaderSupportsLink('chapter.xhtml', 'javascript:alert(1)'),
        isFalse,
      );
    },
  );
  const books = [
    BookRecord(bookNumber: 43, bookName: 'John', bookIndex: 43),
    BookRecord(bookNumber: 46, bookName: '1 Corinthians', bookIndex: 46),
    BookRecord(bookNumber: 58, bookName: 'Hebrews', bookIndex: 58),
  ];
  test(
    'citation parser preserves comma gaps, ranges and chapter continuations',
    () {
      final verses = parseLibraryCitation(
        '(John 3:1,3-4; 4:2; Hebrews 11:1.)',
        books,
      );
      expect(verses.map((v) => '${v.book}:${v.chapter}:${v.verse}').toList(), [
        '43:3:1',
        '43:3:3',
        '43:3:4',
        '43:4:2',
        '58:11:1',
      ]);
      expect(parseLibraryCitation('(I Cor. 5:7)', books).single.book, 46);
      for (final invalid in [
        'John 3:1 margin',
        'John 3:4-1',
        'John 3:1 garbage',
        'Unknown 3:1',
        'John 3:1,',
      ]) {
        expect(
          () => parseLibraryCitation(invalid, books),
          throwsFormatException,
        );
      }
    },
  );
  testWidgets('unresolved citation cannot tag a partial passage', (
    tester,
  ) async {
    var tagged = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LibraryVersePopup(
            citation: 'Rev 20:4,16',
            loader: (_) async =>
                throw const FormatException('Verse unavailable'),
            tagger: (_) async {
              tagged = true;
              return 'Unexpected';
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be fully resolved'), findsOneWidget);
    expect(find.byTooltip('Add to active hashtag'), findsNothing);
    expect(tagged, isFalse);
  });
  testWidgets(
    'popup tags displayed verses only and closes to unchanged reading position',
    (tester) async {
      final scroll = ScrollController(initialScrollOffset: 300);
      var tagged = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => LibraryVersePopup(
                        citation: 'John 3:16',
                        loader: (_) async => const [
                          LibraryPopupVerse(
                            LibraryVerseTarget(43, 3, 16),
                            'John 3:16',
                            'Fixture verse text',
                          ),
                        ],
                        tagger: (verses) async {
                          tagged += verses.length;
                          return 'Added to active tag';
                        },
                      ),
                    ),
                    child: const Text('Open verse'),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scroll,
                      children: List.generate(
                        100,
                        (i) =>
                            SizedBox(height: 40, child: Text('Paragraph $i')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = scroll.offset;
      await tester.tap(find.text('Open verse'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Fixture verse text'), findsOneWidget);
      expect(tagged, 0);
      await tester.tap(find.byTooltip('Add to active hashtag'));
      await tester.pumpAndSettle();
      expect(tagged, 1);
      await tester.tap(find.byTooltip('Close verse popup'));
      await tester.pumpAndSettle();
      expect(scroll.offset, before);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
    },
  );
}
