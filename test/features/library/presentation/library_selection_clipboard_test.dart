import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/elibrary_markup_repository.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/presentation/library_book_reader_screen.dart';
import 'package:studybible2/features/library/presentation/library_selection_clipboard.dart';
import 'package:studybible2/features/reader/presentation/highlight_render.dart';

ElibraryMarkupRecord mark(
  int first,
  int last,
  String text,
  String type, {
  int endBlock = 0,
  String? deletedAt,
}) => ElibraryMarkupRecord(
  id: 1,
  libraryItemId: 'book',
  epubHref: 'section',
  startBlockIndex: 0,
  startCharOffset: first,
  endBlockIndex: endBlock,
  endCharOffset: last,
  selectedTextSnapshot: text,
  markupType: type,
  color: '#F7D87D',
  createdAt: '',
  updatedAt: '',
  deletedAt: deletedAt,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const native = MethodChannel('studybible/rich_clipboard');
  MethodCall? rich;
  String? plain;
  setUp(() {
    rich = null;
    plain = null;
    messenger.setMockMethodCallHandler(native, (call) async {
      rich = call;
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        plain = call.arguments['text'] as String;
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test(
    'canonical copy clips source bold, saved underline and highlight, escaping text and citation',
    () async {
      const text = 'One two & <three>.';
      final block = LibraryDocumentBlock(
        id: 'b',
        libraryItemId: 'book',
        sectionId: 's',
        displayOrder: 0,
        blockType: LibraryDocumentBlockType.paragraph,
        plainText: text,
        contentHash: 'h',
        formattedContent: const LibraryFormattedContent(
          nodes: [
            {'type': 'text', 'text': 'One '},
            {
              'type': 'text',
              'text': 'two',
              'marks': ['bold'],
            },
            {'type': 'text', 'text': ' & <three>.'},
          ],
        ).toJson(),
      );
      await copyLibrarySelectionClipboard(
        action: LibrarySelectionRangeAction.copyWithMarkupAndCitation,
        selectedText: 'two & <three>',
        referenceLabel: 'Book & "source"',
        parts: [canonicalLibraryClipboardPart(block, 4, 17)],
        sourceBlocks: [text],
        markups: [
          mark(4, 7, 'two', 'underline'),
          mark(4, 17, 'two & <three>', 'highlight'),
        ],
      );
      expect(rich?.method, 'write');
      expect(rich?.arguments, {
        'text': 'two & <three>\n— Book & "source"',
        'html':
            '<html><body><p><span style="background-color:#f7d87d"><u><b>two</b></u></span><span style="background-color:#f7d87d"> &amp; &lt;three&gt;</span></p><p>— Book &amp; &quot;source&quot;</p></body></html>',
      });
      expect(plain, isNull);
    },
  );

  test(
    'legacy EPUB source emphasis reaches rich clipboard without citation',
    () async {
      const text = 'One two three.';
      final spans = buildLibraryInteractiveEpubSpans(
        html: '<p>One <i>two</i> three.</p>',
        fallbackText: text,
        baseStyle: const TextStyle(),
        selectionHighlightSpec: const HighlightRenderSpec(
          backgroundColor: Colors.yellow,
          textColor: Colors.black,
        ),
        isNightMode: false,
        blockIndex: 0,
        rangeSelection: const LibraryRangeSelection(),
        onWordLongPress: (_) {},
        onWordTap: (_) {},
        onWordLongPressMove: (_) {},
        onWordLongPressMoveDetails: null,
        persistedHighlights: const [],
      );
      await copyLibrarySelectionClipboard(
        action: LibrarySelectionRangeAction.copyWithMarkup,
        selectedText: 'two three',
        referenceLabel: 'Unused citation',
        sourceBlocks: [text],
        parts: [
          LibraryClipboardPart(
            index: 0,
            text: text,
            start: 4,
            end: 13,
            spans: spans,
          ),
        ],
      );
      expect(rich?.arguments, {
        'text': 'two three',
        'html': '<html><body><p><i>two</i> three</p></body></html>',
      });
    },
  );

  test(
    'multi-block saved highlight clips at both ends and keeps paragraph boundaries',
    () async {
      await copyLibrarySelectionRich(
        selectedText: 'two\n\nthree',
        sourceBlocks: ['One two', 'three four'],
        parts: const [
          LibraryClipboardPart(
            index: 0,
            text: 'One two',
            start: 4,
            end: 7,
            spans: [],
          ),
          LibraryClipboardPart(
            index: 1,
            text: 'three four',
            start: 0,
            end: 5,
            spans: [],
          ),
        ],
        markups: [mark(4, 5, 'two\n\nthree', 'highlight', endBlock: 1)],
      );
      expect(rich?.arguments, {
        'text': 'two\n\nthree',
        'html':
            '<html><body><p><span style="background-color:#f7d87d">two</span></p><p><span style="background-color:#f7d87d">three</span></p></body></html>',
      });
    },
  );

  test(
    'stale or deleted markup and mismatched formatted words never change captured text',
    () async {
      await copyLibrarySelectionRich(
        selectedText: 'safe & text',
        sourceBlocks: ['safe & text'],
        parts: const [
          LibraryClipboardPart(
            index: 0,
            text: 'safe & text',
            start: 0,
            end: 11,
            spans: [
              TextSpan(
                text: 'OLD',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ],
        markups: [
          mark(0, 4, 'OLD', 'highlight'),
          mark(0, 4, 'safe', 'highlight', deletedAt: 'deleted'),
        ],
      );
      expect(rich?.arguments, {
        'text': 'safe & text',
        'html': '<html><body><p>safe &amp; text</p></body></html>',
      });
    },
  );

  test(
    'plain copy variants keep existing text semantics and do not invoke native rich copy',
    () async {
      for (final action in [
        LibrarySelectionRangeAction.copyNoCitation,
        LibrarySelectionRangeAction.copyWithCitation,
      ]) {
        await copyLibrarySelectionClipboard(
          action: action,
          selectedText: 'one\n two  ',
          referenceLabel: ' Source ',
          buildParts: () =>
              throw StateError('Plain copy must not parse formatting.'),
          sourceBlocks: const [],
        );
        expect(
          plain,
          action == LibrarySelectionRangeAction.copyWithCitation
              ? 'one\n two\n— Source'
              : 'one\n two',
        );
        expect(rich, isNull);
      }
    },
  );

  test(
    'missing native rich bridge falls back to the same exact plain selection and citation',
    () async {
      messenger.setMockMethodCallHandler(
        native,
        (_) async => throw MissingPluginException(),
      );
      await copyLibrarySelectionRich(
        selectedText: '<selected> & words',
        referenceLabel: 'Book 12.3',
        parts: const [],
        sourceBlocks: const [],
      );
      expect(plain, '<selected> & words\n— Book 12.3');
    },
  );

  for (final width in [390.0, 900.0]) {
    testWidgets('rich range action is usable at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final action = await showLibrarySelectionRangeActionsSheet(
                    context,
                    payload: const LibrarySelectionRangeActionsPayload(
                      referenceLabel: 'Book 12.3',
                      previewText: 'selected words',
                      enableClearMarkup: true,
                    ),
                    fontScale: 1,
                  );
                  if (action == null) return;
                  await copyLibrarySelectionClipboard(
                    action: action,
                    selectedText: 'selected words',
                    referenceLabel: 'Book 12.3',
                    sourceBlocks: const ['selected words'],
                    parts: const [
                      LibraryClipboardPart(
                        index: 0,
                        text: 'selected words',
                        start: 0,
                        end: 14,
                        spans: [
                          TextSpan(
                            text: 'selected words',
                            style: TextStyle(fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                    ],
                  );
                },
                child: const Text('Select'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(find.text('Copy With Markup'), findsOneWidget);
      await tester.ensureVisible(find.text('Copy Markup + Citation'));
      await tester.tap(find.text('Copy Markup + Citation'));
      await tester.pumpAndSettle();
      expect(rich?.arguments, {
        'text': 'selected words\n— Book 12.3',
        'html':
            '<html><body><p><i>selected words</i></p><p>— Book 12.3</p></body></html>',
      });
      expect(tester.takeException(), isNull);
    });
  }
}
