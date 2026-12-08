import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/elibrary_database.dart';
import 'package:studybible2/core/database/elibrary_schema.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/library/data/library_document_canonicalizer.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';
import 'package:studybible2/features/library/data/library_catalog_service.dart';
import 'package:studybible2/features/library/data/library_search_navigation_target.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/features/library/presentation/library_book_reader_screen.dart';
import 'package:studybible2/features/library/presentation/library_document_controller.dart';
import 'package:studybible2/features/library/presentation/reader_tilt_autoscroll_controller.dart';
import 'package:studybible2/features/library/presentation/mac_reader_autoscroll_controller.dart';

void main() {
  test(
    'Android and iOS retain narration when pixel autoscroll is disabled',
    () {
      for (final mobile in [(true, false), (false, true)]) {
        expect(
          canonicalReaderNeedsNarrationController(
            steadyScrolling: false,
            isIOS: mobile.$1,
            isAndroid: mobile.$2,
          ),
          isTrue,
        );
      }
      expect(
        canonicalReaderNeedsNarrationController(
          steadyScrolling: true,
          isIOS: false,
          isAndroid: false,
        ),
        isTrue,
      );
      expect(
        canonicalReaderNeedsNarrationController(
          steadyScrolling: false,
          isIOS: false,
          isAndroid: false,
        ),
        isFalse,
      );
    },
  );

  test(
    'margin-note follow progress advances through the linked note group',
    () {
      expect(
        canonicalMarginNoteFollowProgress(
          bodyLength: 100,
          noteLengths: const [300, 100],
          noteIndex: 0,
          noteProgress: 0,
        ),
        .2,
      );
      expect(
        canonicalMarginNoteFollowProgress(
          bodyLength: 100,
          noteLengths: const [300, 100],
          noteIndex: 0,
          noteProgress: .5,
        ),
        .5,
      );
      expect(
        canonicalMarginNoteFollowProgress(
          bodyLength: 100,
          noteLengths: const [300, 100],
          noteIndex: 1,
          noteProgress: 1,
        ),
        1,
      );
    },
  );

  test('margin-note progress resolves into the rendered note text', () {
    expect(
      canonicalSpeechSegmentForProgress(
        bodyText: 'body',
        marginNotes: const ['first note', 'second note'],
        progress: 0,
      ),
      (text: 'body', offset: 0),
    );
    expect(
      canonicalSpeechSegmentForProgress(
        bodyText: 'body',
        marginNotes: const ['first note', 'second note'],
        progress: .5,
      ).text,
      'first note',
    );
    final end = canonicalSpeechSegmentForProgress(
      bodyText: 'body',
      marginNotes: const ['first note', 'second note'],
      progress: 1,
    );
    expect(end.text, 'second note');
    expect(end.offset, 'second note'.length);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'outline and body retain citations and a paragraph tap reports its location',
    (tester) async {
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        final dir = await Directory.systemTemp.createTemp('outline_reader_');
        final db = await databaseFactoryFfi.openDatabase(
          p.join(dir.path, 'library.db'),
        );
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'source.html'));
        await source.writeAsString(
          '<h2>Chapter 6</h2>'
          '<p class="Chapter-summary" data-refcode="DAR 13.3" data-reference-context="contents">Symbols explained.</p>'
          '<p data-refcode="DAR 402.1">And I saw the first seal.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'outline-book',
          source: source,
        );
        final rows = await db.query(
          'library_document_blocks',
          orderBy: 'display_order',
        );
        expect(rows[1]['content_role'], 'chapter_outline');
        expect(rows[1]['reference_context'], 'contents');
        expect(rows[1]['reference_page'], 13);
        expect(rows[2]['reference_page'], 402);
        final controller = LibraryDocumentController(
          libraryItemId: 'outline-book',
          repository: LibraryDocumentRepository(db),
        );
        await controller.initialize();
        return (db: db, dir: dir, controller: controller);
      });
      final target = CallbackReaderAutoScrollTarget();
      final tappedParagraphs = <int>[];
      var openedRangeActions = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanonicalLibraryDocumentBody(
              controller: setup!.controller,
              autoScrollTarget: target,
              onVisibleOrderChanged: (_) {},
              onParagraphTap: tappedParagraphs.add,
              onOpenSelectionMenu: () => openedRangeActions = true,
              textColor: Colors.black,
              showRefCodes: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chapter outline'), findsNothing);
      expect(find.textContaining('From Contents'), findsNothing);
      final paragraphs = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((w) => w.textSpan?.toPlainText())
          .toList();
      expect(paragraphs, contains('Symbols explained. DAR 13.3'));
      expect(paragraphs, contains('And I saw the first seal. DAR 402.1'));
      await tester.tap(
        find.widgetWithText(
          SelectableText,
          'And I saw the first seal. DAR 402.1',
        ),
      );
      await tester.pump();
      expect(tappedParagraphs, [2]);
      expect(openedRangeActions, isFalse);
      final body = find.widgetWithText(
        SelectableText,
        'And I saw the first seal. DAR 402.1',
      );
      final editable = tester.state<EditableTextState>(
        find.descendant(of: body, matching: find.byType(EditableText)),
      );
      const range = TextSelection(baseOffset: 6, extentOffset: 18);
      editable.userUpdateTextEditingValue(
        editable.currentTextEditingValue.copyWith(selection: range),
        SelectionChangedCause.drag,
      );
      await tester.pump();
      final render = editable.renderEditable;
      final selectedBox = render.getBoxesForSelection(range).first;
      await tester.tapAt(render.localToGlobal(selectedBox.toRect().center));
      await tester.pump();
      expect(openedRangeActions, isTrue);
      expect(editable.currentTextEditingValue.selection, range);
      expect(tappedParagraphs, [2]);

      openedRangeActions = false;
      final otherBox = render
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 3),
          )
          .first;
      await tester.tapAt(render.localToGlobal(otherBox.toRect().center));
      await tester.pump();
      expect(openedRangeActions, isFalse);
      expect(tappedParagraphs, [2, 2]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await setup.db.close();
        await setup.dir.delete(recursive: true);
      });
    },
  );

  testWidgets(
    'active recorded margin-note cue opens notes on update and initial mount',
    (tester) async {
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        final dir = await Directory.systemTemp.createTemp(
          'margin_note_reader_',
        );
        final db = await databaseFactoryFfi.openDatabase(
          p.join(dir.path, 'library.db'),
        );
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'source.html'));
        await source.writeAsString(
          '<p data-refcode="SDP 14.3">The owning paragraph.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'margin-book',
          source: source,
        );
        final row = (await db.query(
          'library_document_blocks',
          where: 'library_item_id = ?',
          whereArgs: const <Object?>['margin-book'],
          limit: 1,
        )).single;
        final formatted = LibraryFormattedContent.fromJson(
          row['formatted_content']?.toString(),
        );
        await db.update(
          'library_document_blocks',
          <String, Object?>{
            'formatted_content': LibraryFormattedContent(
              nodes: formatted.nodes,
              alignment: formatted.alignment,
              metadata: <String, Object?>{
                ...formatted.metadata,
                'margin_notes': <Map<String, Object?>>[
                  <String, Object?>{'text': 'Deuteronomy 4:14.'},
                ],
              },
            ).toJson(),
          },
          where: 'id = ?',
          whereArgs: <Object?>[row['id']],
        );
        final controller = LibraryDocumentController(
          libraryItemId: 'margin-book',
          repository: LibraryDocumentRepository(db),
        );
        await controller.initialize();
        return (
          db: db,
          dir: dir,
          controller: controller,
          blockId: row['id']!.toString(),
        );
      });
      final target = CallbackReaderAutoScrollTarget();

      Widget reader(String? activeMarginNotesBlockId) => MaterialApp(
        home: Scaffold(
          body: CanonicalLibraryDocumentBody(
            controller: setup!.controller,
            autoScrollTarget: target,
            onVisibleOrderChanged: (_) {},
            textColor: Colors.black,
            narrationMarginNotesBlockId: activeMarginNotesBlockId,
          ),
        ),
      );

      await tester.pumpWidget(reader(null));
      await tester.pumpAndSettle();
      expect(find.text('Deuteronomy 4:14.'), findsNothing);

      await tester.pumpWidget(reader(setup!.blockId));
      await tester.pumpAndSettle();
      expect(find.text('Deuteronomy 4:14.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(reader(setup.blockId));
      await tester.pumpAndSettle();
      expect(find.text('Deuteronomy 4:14.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await setup.db.close();
        await setup.dir.delete(recursive: true);
      });
    },
  );

  LibraryDocumentBlock block({
    String text = 'Visible heading',
    String? sourceRefcode = 'SSP 1.2',
    LibraryDocumentBlockType blockType = LibraryDocumentBlockType.paragraph,
    LibraryFormattedContent? formatted,
  }) => LibraryDocumentBlock(
    id: 'stable-block',
    libraryItemId: 'item',
    sectionId: 'section',
    displayOrder: 3,
    blockType: blockType,
    plainText: text,
    formattedContent: (formatted ?? LibraryFormattedContent.plain(text))
        .toJson(),
    sourceRefcode: sourceRefcode,
    sourceHref: 'capture.html',
    contentHash: 'hash',
  );

  group('canonical Contents hierarchy', () {
    LibraryDocumentBlock heading(
      String id,
      String text,
      String href, {
      String role = 'chapter',
    }) => LibraryDocumentBlock(
      id: id,
      libraryItemId: 'item',
      sectionId: 'section',
      displayOrder: 1,
      blockType: LibraryDocumentBlockType.heading,
      plainText: text,
      formattedContent: LibraryFormattedContent(
        nodes: <Map<String, Object?>>[
          <String, Object?>{'type': 'text', 'text': text},
        ],
        metadata: <String, Object?>{'heading_role': role},
      ).toJson(),
      sourceHref: href,
      contentHash: 'hash-$id',
    );

    LibraryCatalogNavigationItem nav(
      String id,
      String label,
      String href, {
      String? parentId,
      int depth = 0,
      String? contentKind,
    }) => LibraryCatalogNavigationItem(
      id: id,
      parentId: parentId,
      label: label,
      href: href,
      anchorId: null,
      spineIndex: null,
      sortOrder: depth,
      depth: depth,
      navType: null,
      contentKind: contentKind,
      isFrontMatter: false,
      isBodyStart: false,
      bodyOrder: null,
    );

    test('uses the EPUB navigation tree to group cross-file chapters', () {
      final depths = canonicalContentsHeadingDepths(
        headings: <LibraryDocumentBlock>[
          heading('section', 'Experience and Views', 'section.xhtml'),
          heading('chapter', 'My First Vision', 'vision.xhtml'),
          heading(
            'subheading',
            'Texts Referred to on Preceding Page',
            'vision.xhtml',
            role: 'section',
          ),
        ],
        navigationItems: <LibraryCatalogNavigationItem>[
          nav('section-nav', 'Experience and Views', 'section.xhtml'),
          nav(
            'chapter-nav',
            'My First Vision',
            'vision.xhtml#start',
            parentId: 'section-nav',
            depth: 1,
          ),
        ],
      );

      expect(depths, <String, int>{
        'section': 0,
        'chapter': 1,
        'subheading': 2,
      });
    });

    test('falls back to heading roles when navigation rows are absent', () {
      final depths = canonicalContentsHeadingDepths(
        headings: <LibraryDocumentBlock>[
          heading('chapter', 'Chapter', 'chapter.xhtml'),
          heading('section', 'Section', 'chapter.xhtml', role: 'section'),
          heading('minor', 'Minor', 'chapter.xhtml', role: 'minor'),
        ],
        navigationItems: const <LibraryCatalogNavigationItem>[],
      );

      expect(depths, <String, int>{'chapter': 0, 'section': 1, 'minor': 2});
    });

    test('ignores support rows and can fall back to normalized labels', () {
      final depths = canonicalContentsHeadingDepths(
        headings: <LibraryDocumentBlock>[
          heading('chapter', 'My First Vision!', 'synthetic/vision.xhtml'),
        ],
        navigationItems: <LibraryCatalogNavigationItem>[
          nav('about', 'About', 'about.xhtml', contentKind: 'about'),
          nav(
            'chapter-nav',
            'My First Vision',
            'actual/vision.xhtml',
            parentId: 'about',
            depth: 1,
          ),
        ],
      );

      expect(depths['chapter'], 0);
    });
  });

  group('inline canonical reference codes', () {
    const bodyStyle = TextStyle(fontSize: 18, color: Colors.black);
    const referenceStyle = TextStyle(
      fontSize: 12.96,
      color: Color(0xA6000000),
      fontWeight: FontWeight.w500,
    );

    List<InlineSpan> spansFor(
      LibraryDocumentBlock sourceBlock, {
      bool visible = true,
    }) => canonicalInlineTextSpans(
      block: sourceBlock,
      formatted: LibraryFormattedContent.fromJson(sourceBlock.formattedContent),
      bodyStyle: bodyStyle,
      referenceStyle: referenceStyle,
      showReferenceCode: visible,
    );

    String plainText(List<InlineSpan> spans) =>
        TextSpan(children: spans).toPlainText();

    test('appends the code inline after one normal space', () {
      final sourceBlock = block(
        text: 'The Saviour revealed the truth in Revelation.',
        sourceRefcode: 'SSP 14.1',
      );

      final rendered = plainText(spansFor(sourceBlock));

      expect(
        rendered,
        'The Saviour revealed the truth in Revelation. SSP 14.1',
      );
      expect(rendered, isNot(contains('\nSSP 14.1')));
      expect(sourceBlock.plainText, endsWith('Revelation.'));
      expect(sourceBlock.id, 'stable-block');
    });

    test('hiding codes removes only the appended presentation span', () {
      final sourceBlock = block(text: 'Body text.', sourceRefcode: 'SSP 14.1');

      expect(plainText(spansFor(sourceBlock, visible: false)), 'Body text.');
      expect(sourceBlock.sourceRefcode, 'SSP 14.1');
      expect(sourceBlock.plainText, 'Body text.');
    });

    test('does not duplicate a code already present in source text', () {
      final sourceBlock = block(
        text: 'Body text. SSP 14.1',
        sourceRefcode: 'SSP 14.1',
      );

      expect(plainText(spansFor(sourceBlock)), 'Body text. SSP 14.1');
    });

    test('restores exact COL 162.4 page and citation boundary spaces', () {
      const text =
          'The work of redemption involves consequences of which [163] '
          'it is difficult for man to have any conception. “Eye hath not '
          'seen, nor ear heard, neither have entered into the heart of man, '
          'the things which God hath prepared for them that love Him.” '
          '1 Corinthians 2:9.';
      final sourceBlock = block(
        text: text,
        sourceRefcode: null,
        formatted: const LibraryFormattedContent(
          nodes: <Map<String, Object?>>[
            <String, Object?>{
              'type': 'text',
              'text': 'The work of redemption involves consequences of which',
            },
            <String, Object?>{'type': 'text', 'text': '[163]'},
            <String, Object?>{
              'type': 'text',
              'text':
                  'it is difficult for man to have any conception. “Eye hath '
                  'not seen, nor ear heard, neither have entered into the heart '
                  'of man, the things which God hath prepared for them that '
                  'love Him.”',
            },
            <String, Object?>{'type': 'text', 'text': '1 Corinthians 2:9'},
            <String, Object?>{'type': 'text', 'text': '.'},
          ],
        ),
      );

      expect(plainText(spansFor(sourceBlock)), text);
    });

    test('does not invent a space at a source-confirmed emphasis split', () {
      final sourceBlock = block(
        text: 'unreasonable',
        sourceRefcode: null,
        formatted: const LibraryFormattedContent(
          nodes: <Map<String, Object?>>[
            <String, Object?>{'type': 'text', 'text': 'un'},
            <String, Object?>{
              'type': 'text',
              'text': 'reasonable',
              'marks': <String>['italic'],
            },
          ],
        ),
      );

      expect(plainText(spansFor(sourceBlock)), 'unreasonable');
    });

    test('keeps the existing no-gap-before-punctuation normalization', () {
      final sourceBlock = block(
        text: 'Greek, τὰ ἅγια , the holy places',
        sourceRefcode: null,
        formatted: const LibraryFormattedContent(
          nodes: <Map<String, Object?>>[
            <String, Object?>{'type': 'text', 'text': 'Greek, τὰ ἅγια'},
            <String, Object?>{'type': 'text', 'text': ', the holy places'},
          ],
        ),
      );

      expect(
        plainText(spansFor(sourceBlock)),
        'Greek, τὰ ἅγια, the holy places',
      );
    });

    test('does not append codes to headings, images, or rules', () {
      for (final type in <LibraryDocumentBlockType>[
        LibraryDocumentBlockType.heading,
        LibraryDocumentBlockType.image,
        LibraryDocumentBlockType.horizontalRule,
      ]) {
        final sourceBlock = block(
          text: 'Non-paragraph content',
          sourceRefcode: 'SSP 14.1',
          blockType: type,
        );
        expect(plainText(spansFor(sourceBlock)), 'Non-paragraph content');
      }
    });

    test('uses the supplied subdued, smaller reference style', () {
      final spans = spansFor(
        block(text: 'Body text.', sourceRefcode: 'SSP 14.1'),
      );
      final reference = spans.last as TextSpan;

      expect(reference.text, ' SSP 14.1');
      expect(reference.style?.fontSize, lessThan(bodyStyle.fontSize!));
      expect(reference.style?.color?.a, lessThan(bodyStyle.color!.a));
      expect(reference.style?.fontWeight, FontWeight.w500);
    });
  });

  test('production subtitle hides acquisition provenance without mutation', () {
    for (final provenance in <String>[
      'capture',
      'capturedHtml',
      'CaptureClipper',
      'Imported HTML',
    ]) {
      final sourceBlock = block();
      final location = LibraryDocumentLocation(
        block: sourceBlock,
        sectionTitle: provenance,
        heading: null,
      );
      expect(canonicalVisibleReaderSubtitle(location), isNull);
      expect(sourceBlock.sourceHref, 'capture.html');
      expect(sourceBlock.sourceRefcode, 'SSP 1.2');
    }
    expect(
      canonicalVisibleReaderSubtitle(
        LibraryDocumentLocation(
          block: block(),
          sectionTitle: 'Second Edition',
          heading: null,
        ),
      ),
      'Second Edition',
    );
  });

  test('canonical palette follows established sepia and night themes', () {
    final sepiaTheme = buildAppTheme(AppThemeMode.sepia);
    final sepia = canonicalReaderPalette(sepiaTheme, AppThemeMode.sepia);
    expect(sepia.background, sepiaTheme.scaffoldBackgroundColor);
    expect(sepia.foreground, sepiaTheme.colorScheme.onSurface);

    final night = canonicalReaderPalette(
      buildAppTheme(AppThemeMode.night),
      AppThemeMode.night,
    );
    expect(night.background, const Color(0xFF0B0D11));
    expect(night.foreground, const Color(0xFFF7F1E5));
  });

  test('legacy rollout flags no longer control production routing', () {
    expect(useCanonicalLibraryReader, isFalse);
    expect(useCanonicalCaptureClipperReader, isFalse);
    expect(
      shouldAttemptCanonicalDocumentReader(
        item: _item(fileFormat: 'html', sourceType: 'egw_html_capture'),
      ),
      isTrue,
    );
    expect(
      selectLibraryReaderImplementation(
        featureEnabled: false,
        canonicalComplete: true,
      ),
      LibraryReaderImplementation.legacy,
    );
    expect(
      selectLibraryReaderImplementation(
        featureEnabled: true,
        canonicalComplete: false,
      ),
      LibraryReaderImplementation.legacy,
    );
    expect(
      selectLibraryReaderImplementation(
        featureEnabled: true,
        canonicalComplete: true,
      ),
      LibraryReaderImplementation.canonical,
    );
  });

  test('capability routing supports CaptureClipper and managed EPUBs', () {
    final ssp = _item(fileFormat: 'html', sourceType: 'egw_html_capture');
    final managedEpub = _item(
      fileFormat: 'epub',
      sourceType: 'official_download',
      relativePath: 'ePubs/EGW/EGW_Books/book.epub',
      collectionName: 'EGW Books',
    );
    expect(LibraryBookReaderScreen(item: ssp).enableCanonicalReader, isTrue);
    expect(
      LibraryBookReaderScreen(item: managedEpub).enableCanonicalReader,
      isTrue,
    );
    expect(shouldAttemptCanonicalDocumentReader(item: ssp), isTrue);
    expect(shouldAttemptCanonicalDocumentReader(item: managedEpub), isTrue);
    expect(
      supportsCanonicalCaptureClipperReader(
        _item(fileFormat: 'html', sourceType: 'egw_html_capture'),
      ),
      isTrue,
    );
    expect(
      supportsCanonicalCaptureClipperReader(
        _item(fileFormat: 'epub', sourceType: 'epub'),
      ),
      isFalse,
    );
    expect(
      supportsCanonicalCaptureClipperReader(
        _item(fileFormat: 'html', sourceType: 'user_added'),
      ),
      isFalse,
    );
    expect(shouldAttemptCanonicalDocumentReader(item: managedEpub), isTrue);
    expect(
      shouldAttemptCanonicalDocumentReader(
        item: _item(fileFormat: 'html', sourceType: 'user_added'),
      ),
      isFalse,
    );
  });

  test(
    'steady autoscroll covers Android and Mac while leaving iOS tilt alone',
    () {
      expect(
        shouldUseMacReaderAutoscroll(isMacOS: true, isProofHarness: false),
        isTrue,
      );
      expect(
        shouldUseMacReaderAutoscroll(isMacOS: false, isProofHarness: false),
        isFalse,
      );
      expect(
        shouldUseMacReaderAutoscroll(isMacOS: true, isProofHarness: true),
        isFalse,
      );
      expect(
        shouldUseSteadyReaderAutoscroll(isIOS: false, isProofHarness: false),
        isTrue,
      );
      expect(
        shouldUseSteadyReaderAutoscroll(
          isIOS: false,
          isAndroid: true,
          isProofHarness: false,
        ),
        isFalse,
      );
      expect(
        shouldUseSteadyReaderAutoscroll(isIOS: true, isProofHarness: false),
        isFalse,
      );
    },
  );

  testWidgets('failed lazy preparation falls back to the legacy reader', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CanonicalLibraryReaderGate(
          item: _item(fileFormat: 'html', sourceType: 'egw_html_capture'),
          prepare: (_) async {
            attempts++;
            throw StateError('injected conversion failure');
          },
          legacyBuilder: (_) =>
              const SizedBox(key: ValueKey('legacy-reader-fallback')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(
      find.byKey(const ValueKey('legacy-reader-fallback')),
      findsOneWidget,
    );
    expect(find.byType(CanonicalLibraryReaderScreen), findsNothing);
  });

  testWidgets(
    'flat native list crosses heading boundary with one scroll target',
    (tester) async {
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final dir = await Directory.systemTemp.createTemp('canonical_widget_');
        final db = await openDatabase(p.join(dir.path, 'test.db'));
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'ssp.html'));
        await source.writeAsBytes(
          await File(
            'test/fixtures/elibrary/ssp_canonical_poc.html',
          ).readAsBytes(),
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'item',
          source: source,
        );
        final controller = LibraryDocumentController(
          libraryItemId: 'item',
          repository: LibraryDocumentRepository(db),
        );
        await controller.initialize();
        return (controller: controller, db: db, dir: dir);
      });
      final completedSetup = setup!;
      final controller = completedSetup.controller;
      final target = CallbackReaderAutoScrollTarget();
      final steady = MacReaderAutoScrollController(
        scrollTarget: target,
        driveFrames: false,
      );
      addTearDown(steady.dispose);
      final visible = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 220,
              child: CanonicalLibraryDocumentBody(
                controller: controller,
                autoScrollTarget: target,
                onVisibleOrderChanged: visible.add,
                textColor: Colors.black,
                onManualScroll: steady.stopForManualInteraction,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ScrollablePositionedList), findsOneWidget);
      expect(target.isAttached, isTrue);
      expect(find.text('Chapter 1'), findsOneWidget);
      // The autoscroll target must own the visible position immediately; a
      // user drag must not be required to initialize that connection.
      final scrollableFinder = find.descendant(
        of: find.byKey(const ValueKey('canonical-flat-list')),
        matching: find.byType(Scrollable),
      );
      final visiblePosition = tester
          .state<ScrollableState>(scrollableFinder.first)
          .position;
      final initialOffset = visiblePosition.pixels;
      steady.setSignedStep(1);
      steady.tick(const Duration(seconds: 1));
      await tester.pump();
      final slowOffset = visiblePosition.pixels;
      expect(slowOffset, greaterThan(initialOffset));
      steady.setSignedStep(20);
      steady.tick(const Duration(milliseconds: 100));
      await tester.pump();
      final fastOffset = visiblePosition.pixels;
      expect(fastOffset - slowOffset, greaterThan(slowOffset - initialOffset));
      steady.setSignedStep(-1);
      steady.tick(const Duration(milliseconds: 500));
      await tester.pump();
      expect(visiblePosition.pixels, lessThan(fastOffset));
      steady.setSignedStep(0);
      final stoppedOffset = visiblePosition.pixels;
      steady.tick(const Duration(seconds: 2));
      await tester.pump();
      expect(visiblePosition.pixels, stoppedOffset);
      expect(
        identical(
          visiblePosition,
          tester.state<ScrollableState>(scrollableFinder.first).position,
        ),
        isTrue,
      );
      await tester.drag(
        find.byType(ScrollablePositionedList),
        const Offset(0, -20),
      );
      await tester.pump();
      expect(steady.isActive, isFalse);
      expect(target.scrollBy(260), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Chapter 2'), findsOneWidget);
      expect(visible.any((order) => order >= 4), isTrue);
      expect(controller.blockAt(0)!.plainText, 'Chapter 1');
      expect(controller.blockAt(4)!.plainText, 'Chapter 2');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await completedSetup.db.close();
        await completedSetup.dir.delete(recursive: true);
      });
    },
  );

  testWidgets('explicit search target scrolls to its exact canonical block', (
    tester,
  ) async {
    final setup = await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp(
        'canonical_search_target_',
      );
      final db = await openDatabase(p.join(dir.path, 'test.db'));
      await ELibrarySchema.ensure(db);
      final source = File(p.join(dir.path, 'ssp.html'));
      await source.writeAsBytes(
        await File(
          'test/fixtures/elibrary/ssp_canonical_poc.html',
        ).readAsBytes(),
      );
      await const LibraryDocumentCanonicalizer().canonicalize(
        db: db,
        libraryItemId: 'item',
        source: source,
      );
      final controller = LibraryDocumentController(
        libraryItemId: 'item',
        repository: LibraryDocumentRepository(db),
      );
      await controller.initialize();
      return (controller: controller, db: db, dir: dir);
    });
    final completedSetup = setup!;
    var positioned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 180,
            child: CanonicalLibraryDocumentBody(
              controller: completedSetup.controller,
              autoScrollTarget: CallbackReaderAutoScrollTarget(),
              onVisibleOrderChanged: (_) {},
              textColor: Colors.black,
              onManualScroll: () {},
              initialScrollOrder: 4,
              onInitialScrollCompleted: () => positioned = true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(positioned, isTrue);
    expect(find.text('Chapter 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await completedSetup.db.close();
      await completedSetup.dir.delete(recursive: true);
    });
  });

  testWidgets(
    'async explicit target remounts at the requested paragraph instead of '
    'saved cover front matter',
    (tester) async {
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final dir = await Directory.systemTemp.createTemp(
          'canonical_async_explicit_target_',
        );
        final db = await openDatabase(p.join(dir.path, 'test.db'));
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'book.html'));
        final frontMatter = List<String>.generate(
          130,
          (index) => '<p>Front matter paragraph $index.</p>',
        ).join();
        await source.writeAsString(
          '<img alt="Cover">$frontMatter<h1>Chapter 1</h1>'
          '<p>The requested commentary paragraph is visibly mounted.</p>'
          '<h1>Chapter 2</h1><p>Later paragraph.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'item',
          source: source,
        );
        final targetRow = (await db.rawQuery(
          '''
          SELECT b.*, sm.source_href AS mapped_href,
                 sm.legacy_paragraph_index
          FROM library_document_blocks b
          JOIN library_block_source_map sm
            ON sm.library_item_id = b.library_item_id
            AND sm.block_id = b.id
          WHERE b.library_item_id = ? AND b.plain_text = ?
          ''',
          <Object?>[
            'item',
            'The requested commentary paragraph is visibly mounted.',
          ],
        )).single;
        final cover = (await db.query(
          'library_document_blocks',
          where: 'library_item_id = ?',
          whereArgs: const <Object?>['item'],
          orderBy: 'display_order',
          limit: 1,
        )).single;
        const pathProviderChannel = MethodChannel(
          'plugins.flutter.io/path_provider',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pathProviderChannel,
              (call) async => dir.path,
            );
        return (
          db: db,
          dir: dir,
          target: LibrarySearchNavigationTarget(
            libraryItemId: 'item',
            textBlockId: 0,
            href: targetRow['mapped_href']!.toString(),
            paragraphIndex: (targetRow['legacy_paragraph_index'] as num)
                .toInt(),
            paragraphOnSection: (targetRow['legacy_paragraph_index'] as num)
                .toInt(),
            stableSourceReference: targetRow['plain_text']!.toString(),
          ),
          coverId: cover['id']!.toString(),
        );
      });
      final completedSetup = setup!;
      await tester.pumpWidget(
        MaterialApp(
          home: CanonicalLibraryReaderScreen(
            item: _item(
              fileFormat: 'html',
              sourceType: 'egw_html_capture',
              lastOpened: DateTime.utc(2026, 1, 1),
              anchorId: 'canonical:${completedSetup.coverId}',
              paragraphIndex: 0,
              epubHref: 'book.html',
            ),
            repository: LibraryDocumentRepository(completedSetup.db),
            searchTarget: completedSetup.target,
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
        if (find
            .text('The requested commentary paragraph is visibly mounted.')
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }

      expect(
        find.text('The requested commentary paragraph is visibly mounted.'),
        findsOneWidget,
      );
      expect(find.text('Front matter paragraph 0.'), findsNothing);
      final listState = tester.state(
        find.byType(ScrollablePositionedList).first,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        identical(
          listState,
          tester.state(find.byType(ScrollablePositionedList).first),
        ),
        isTrue,
        reason: 'the explicit target remount must happen once, not loop',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.runAsync(() async {
        await UserDatabase.instance.close();
        await ELibraryDatabase.instance.close();
        await completedSetup.db.close();
        await completedSetup.dir.delete(recursive: true);
      });
    },
  );

  testWidgets(
    'first-time book open lands at the Chapter 1 heading, not partway '
    'through its body',
    (tester) async {
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final dir = await Directory.systemTemp.createTemp(
          'canonical_first_open_landing_',
        );
        final db = await openDatabase(p.join(dir.path, 'test.db'));
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'book.html'));
        // More front matter than the controller's default window radius (50)
        // so the loaded window around the Chapter 1 heading leaves a run of
        // unmeasured placeholder blocks between it and the top of the list —
        // the exact shape that broke a live `jumpTo()` on first open.
        final frontMatter = List<String>.generate(
          120,
          (index) => '<p>Front matter paragraph $index.</p>',
        ).join();
        final chapterOneBody = List<String>.generate(
          60,
          (index) => '<p>Chapter 1 body paragraph $index.</p>',
        ).join();
        await source.writeAsString(
          '$frontMatter<h1>Chapter 1</h1>$chapterOneBody<h1>Chapter 2</h1>'
          '<p>Chapter 2 body paragraph 0.</p>',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'item',
          source: source,
        );
        // `_CanonicalLibraryReaderScreenState.initState` also kicks off
        // unrelated settings/font-scale loads that reach path_provider —
        // mock it so those fire-and-forget calls resolve instead of
        // throwing MissingPluginException mid-test.
        const pathProviderChannel = MethodChannel(
          'plugins.flutter.io/path_provider',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pathProviderChannel,
              (call) async => dir.path,
            );
        return (db: db, dir: dir);
      });
      final completedSetup = setup!;
      await tester.pumpWidget(
        MaterialApp(
          home: CanonicalLibraryReaderScreen(
            item: _item(fileFormat: 'html', sourceType: 'egw_html_capture'),
            repository: LibraryDocumentRepository(completedSetup.db),
          ),
        ),
      );
      await tester.pump();
      // `_initializeAtSearchTarget` issues its own real sqflite ffi queries
      // from initState, after the widget has already mounted. Those calls
      // run on a background isolate and only make progress on a real event
      // loop tick, which plain `pump()` (fake-async) does not provide —
      // interleave a real-zone tick so they can actually settle.
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Chapter 1').evaluate().isNotEmpty) break;
      }

      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.text('Front matter paragraph 0.'), findsNothing);
      final headingTop = tester.getTopLeft(find.text('Chapter 1')).dy;
      final bodyTop = tester
          .getTopLeft(find.text('Chapter 1 body paragraph 0.'))
          .dy;
      expect(headingTop, lessThan(bodyTop));
      final listTop = tester
          .getTopLeft(find.byKey(const ValueKey('canonical-flat-list')))
          .dy;
      // Flush (alignment 0) landing puts the heading right at the list's own
      // top edge, modulo its list padding; the pre-fix 0.08 alignment would
      // have offset it by roughly 8% of the viewport height (~47px here)
      // instead.
      expect(headingTop - listTop, lessThan(30));

      await tester.pumpWidget(const SizedBox.shrink());
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null);
      await tester.runAsync(() async {
        // The screen's own settings/font-scale loads opened the
        // UserDatabase/ELibraryDatabase singletons against this test's temp
        // directory (via the path_provider mock above). Close them before
        // deleting that directory, or the live connection outlives its
        // backing file and the next test to touch either singleton hits a
        // spurious disk I/O error.
        await UserDatabase.instance.close();
        await ELibraryDatabase.instance.close();
        await completedSetup.db.close();
        await completedSetup.dir.delete(recursive: true);
      });
    },
  );

  testWidgets(
    'section arrows follow authored Contents immediately after a Contents jump',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final setup = await tester.runAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final dir = await Directory.systemTemp.createTemp(
          'canonical_authored_section_navigation_',
        );
        final db = await openDatabase(p.join(dir.path, 'test.db'));
        await ELibrarySchema.ensure(db);
        final source = File(p.join(dir.path, 'book.html'));
        String body(String label) => List<String>.generate(
          25,
          (index) => '<p>$label body paragraph $index.</p>',
        ).join();
        await source.writeAsString(
          '<h1>Introduction</h1>${body('Introduction')}'
          '<h1>A Word to the Reader</h1>${body('Reader')}'
          '<h1>Chapter 1</h1>${body('Chapter one')}'
          '<h2>An internal chapter subheading</h2>${body('More chapter one')}'
          '<h1>Chapter 2</h1>${body('Chapter two')}'
          '<h1>General Index</h1>${body('Index')}',
        );
        await const LibraryDocumentCanonicalizer().canonicalize(
          db: db,
          libraryItemId: 'item',
          source: source,
        );
        final rows = await db.query(
          'library_document_blocks',
          where: 'library_item_id = ? AND block_type = ?',
          whereArgs: const <Object?>['item', 'heading'],
          orderBy: 'display_order',
        );
        final byLabel = <String, Map<String, Object?>>{
          for (final row in rows) row['plain_text']!.toString(): row,
        };
        await db.delete(
          'library_document_navigation',
          where: 'library_item_id = ?',
          whereArgs: const <Object?>['item'],
        );
        final labels = <String>[
          'Introduction',
          'A Word to the Reader',
          'Chapter 1',
          'Chapter 2',
          'General Index',
        ];
        for (var index = 0; index < labels.length; index++) {
          final row = byLabel[labels[index]]!;
          await db.insert('library_document_navigation', <String, Object?>{
            'id': 'nav-$index',
            'library_item_id': 'item',
            'label': labels[index],
            'depth': 0,
            'display_order': index,
            'source_href': 'book.html',
            'source_anchor': 'destination-$index',
            'target_block_id': row['id'],
          });
        }
        const pathProviderChannel = MethodChannel(
          'plugins.flutter.io/path_provider',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pathProviderChannel,
              (_) async => dir.path,
            );
        return (db: db, dir: dir);
      });
      final completedSetup = setup!;
      await tester.pumpWidget(
        MaterialApp(
          home: CanonicalLibraryReaderScreen(
            item: _item(fileFormat: 'html', sourceType: 'egw_html_capture'),
            repository: LibraryDocumentRepository(completedSetup.db),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Chapter 1').evaluate().isNotEmpty) break;
      }

      await tester.tap(find.text('Contents'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Introduction').evaluate().length > 1) break;
      }
      expect(find.text('Introduction'), findsWidgets);
      await tester.tap(find.text('Introduction').last);
      // Press Next before the remounted list can report its new visible row.
      // The command must already regard Introduction as the current entry.
      await tester.pump();
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.keyboard_double_arrow_right),
          )
          .onPressed!();
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
        final bodyHeading = find.descendant(
          of: find.byKey(const ValueKey('canonical-flat-list')),
          matching: find.text('A Word to the Reader'),
        );
        if (bodyHeading.evaluate().isNotEmpty) break;
      }

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('canonical-flat-list')),
          matching: find.text('A Word to the Reader'),
        ),
        findsOneWidget,
      );
      expect(find.text('Chapter 2'), findsNothing);
      expect(find.text('An internal chapter subheading'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null);
      await tester.runAsync(() async {
        await UserDatabase.instance.close();
        await ELibraryDatabase.instance.close();
        await completedSetup.db.close();
        await completedSetup.dir.delete(recursive: true);
      });
    },
  );

  testWidgets('Contents target waits for its coalesced long-document window', (
    tester,
  ) async {
    final setup = await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp(
        'canonical_contents_window_race_',
      );
      final db = await openDatabase(p.join(dir.path, 'test.db'));
      await ELibrarySchema.ensure(db);
      final source = File(p.join(dir.path, 'long.html'));
      String chapter(String title, int count) =>
          '<h1>$title</h1>${List<String>.generate(count, (index) => '<p>$title body paragraph $index.</p>').join()}';
      await source.writeAsString(
        chapter('Chapter 1', 260) +
            chapter('Chapter 8', 260) +
            chapter('Chapter 9', 260),
      );
      await const LibraryDocumentCanonicalizer().canonicalize(
        db: db,
        libraryItemId: 'item',
        source: source,
      );
      final repository = LibraryDocumentRepository(db);
      final controller = LibraryDocumentController(
        libraryItemId: 'item',
        repository: repository,
        windowRadius: 25,
      );
      await controller.initialize();
      final headings = await repository.loadHeadings('item');
      final chapterEight = headings.firstWhere(
        (heading) => heading.plainText == 'Chapter 8',
      );
      final chapterNine = headings.firstWhere(
        (heading) => heading.plainText == 'Chapter 9',
      );
      // Mimics selecting Contents while a previous distant chapter window
      // is still being requested. The second Future must not complete until
      // its own target has replaced the earlier request.
      final firstRequest = controller.ensureWindow(chapterEight.displayOrder);
      final targetRequest = controller.ensureWindow(chapterNine.displayOrder);
      await targetRequest;
      expect(controller.blockAt(chapterNine.displayOrder), isNotNull);
      await firstRequest;
      return (
        controller: controller,
        chapterNine: chapterNine,
        db: db,
        dir: dir,
      );
    });
    final completedSetup = setup!;
    await tester.runAsync(() async {
      await completedSetup.db.close();
      await completedSetup.dir.delete(recursive: true);
    });
  });

  group('canonicalContentsCurrentHeading', () {
    LibraryDocumentBlock headingAt(int order, String text) =>
        LibraryDocumentBlock(
          id: 'heading-$order',
          libraryItemId: 'item',
          sectionId: 'section',
          displayOrder: order,
          blockType: LibraryDocumentBlockType.heading,
          plainText: text,
          formattedContent: LibraryFormattedContent.plain(text).toJson(),
          sourceHref: 'chapter-$order.xhtml',
          contentHash: 'hash-$order',
        );

    final headings = <LibraryDocumentBlock>[
      headingAt(0, 'Foreword'),
      headingAt(20, 'Chapter 1 - Christ Our Righteousness'),
      headingAt(105, 'Chapter 2 - A Message of Supreme Importance'),
      headingAt(133, 'Chapter 3 - Preparatory Messages'),
    ];

    test('selects the heading actually containing the current position', () {
      // Reproduces the reported bug: the reader has scrolled into Chapter 2
      // (a paragraph right after its heading at order 105) — Contents must
      // highlight Chapter 2, not the previous, already-passed Chapter 1.
      final current = canonicalContentsCurrentHeading(
        headings: headings,
        currentOrder: 106,
      );
      expect(current?.plainText, 'Chapter 2 - A Message of Supreme Importance');
    });

    test('selects the heading exactly at the current order', () {
      final current = canonicalContentsCurrentHeading(
        headings: headings,
        currentOrder: 105,
      );
      expect(current?.plainText, 'Chapter 2 - A Message of Supreme Importance');
    });

    test('returns null before the first heading', () {
      final current = canonicalContentsCurrentHeading(
        headings: headings,
        currentOrder: -1,
      );
      expect(current, isNull);
    });

    test('selects the last heading once past every heading', () {
      final current = canonicalContentsCurrentHeading(
        headings: headings,
        currentOrder: 9000,
      );
      expect(current?.plainText, 'Chapter 3 - Preparatory Messages');
    });
  });

  test('margin notes flatten into separately selectable source lines', () {
    final lines = canonicalMarginNoteParagraphs(<Map<String, Object?>>[
      <String, Object?>{'text': 'First line.\nSecond line.'},

      <String, Object?>{'text': 'Third line.'},
    ]);

    expect(lines.map((line) => line.text), <String>[
      'First line.',

      'Second line.',

      'Third line.',
    ]);

    expect(lines[1].noteOrder, 0);

    expect(lines[1].lineIndex, 1);

    expect(lines[2].noteOrder, 1);

    expect(lines[2].lineIndex, 0);
  });
}

LibraryCatalogItem _item({
  required String fileFormat,
  required String sourceType,
  String? relativePath,
  String collectionName = 'Pioneer Authors',
  DateTime? lastOpened,
  String? anchorId,
  String? epubHref,
  int? paragraphIndex,
}) => LibraryCatalogItem(
  id: 'item',
  title: 'Test Book',
  author: 'Test Author',
  fileName: fileFormat == 'epub' ? 'book.epub' : 'capture.html',
  fileHash: null,
  relativePath:
      relativePath ??
      (fileFormat == 'epub'
          ? 'ePubs/book.epub'
          : 'TextCaptures/book/capture.html'),
  fileFormat: fileFormat,
  folderType: 'Research',
  libraryRole: 'book',
  collectionName: collectionName,
  sourceSite: null,
  sourceUrl: null,
  sourceType: sourceType,
  coverPath: null,
  dateAdded: null,
  lastOpened: lastOpened,
  indexStatus: 'indexed',
  fileSize: null,
  mimeType: null,
  spineIndex: null,
  anchorId: anchorId,
  epubHref: epubHref,
  paragraphIndex: paragraphIndex,
  navigationCount: 0,
);
