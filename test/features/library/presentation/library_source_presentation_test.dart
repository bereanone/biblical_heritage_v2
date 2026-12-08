import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/library_source_presentation.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/data/optional_book_companions.dart';
import 'package:studybible2/features/library/presentation/canonical_library_reader.dart';
import 'package:studybible2/features/library/presentation/library_narration_text.dart';
import 'package:studybible2/features/reader/data/commentary_research_library_service.dart';

const hash = OptionalBookCompanions.worSingleReaderSource;

LibraryDocumentBlock canonical({
  required String text,
  bool heading = false,
  List<Map<String, Object?>>? nodes,
}) => LibraryDocumentBlock(
  id: 'stable-source-block',
  libraryItemId: 'WOR',
  sectionId: 'chapter-six',
  displayOrder: 1021,
  blockType: heading
      ? LibraryDocumentBlockType.heading
      : LibraryDocumentBlockType.paragraph,
  plainText: text,
  contentHash: 'preserved-content-hash',
  sourceRefcode: heading ? null : 'WOR 103.9',
  sourceHref: 'oebps/content26.xhtml',
  sourceAnchor: 'preserved-anchor',
  formattedContent: LibraryFormattedContent(
    nodes:
        nodes ??
        [
          {'type': 'text', 'text': text},
        ],
  ).toJson(),
);

void main() {
  test(
    'continuation belongs to its published parent and follows visibility',
    () {
      final locator = LibraryContinuationLocator('WOR 101.1', 1);
      expect(locator.code, 'WOR 101.1.1');
      expect(locator.origin, 'studybible_continuation');
      expect(locator.publishedParent, 'WOR 101.1');
      expect(locator.visibleCode(false), isNull);
      expect(locator.visibleCode(true), 'WOR 101.1.1');
      expect(
        () => LibraryContinuationLocator('WOR 101', 1),
        throwsArgumentError,
      );
      expect(
        () => LibraryContinuationLocator('WOR 101.1', 0),
        throwsArgumentError,
      );
    },
  );

  test(
    'EPUB presentation preserves paragraph identity, source text and speech',
    () {
      const blocks = [
        LibraryBookBlock(
          html: '<p>particulars of our</p>',
          text: 'particulars of our',
          kind: 'paragraph',
          referenceCode: 'WOR 101.1',
          bodyOrder: 1020,
        ),
        LibraryBookBlock(
          html: '<h5>Union with Christ</h5>',
          text: 'Union with Christ',
          kind: 'heading',
          headingLevel: 5,
          anchorId: 'original-heading',
          bodyOrder: 1021,
        ),
        LibraryBookBlock(
          html: '<p>Scripture follows.</p>',
          text: 'Scripture follows.',
          kind: 'paragraph',
          referenceCode: 'WOR 101.2',
          bodyOrder: 1022,
        ),
        LibraryBookBlock(
          html: '<p>An Important Question.-“Shall we continue?”</p>',
          text: 'An Important Question.-“Shall we continue?”',
          kind: 'paragraph',
          referenceCode: 'WOR 103.9',
          bodyOrder: 1056,
        ),
      ];
      const source = LibraryBookSection(
        spineIndex: 26,
        entryName: 'OEBPS/content26.xhtml',
        title: 'Crucified, Buried, and Raised',
        paragraphs: ['particulars of our', 'Scripture follows.'],
        blocks: blocks,
      );
      final displayed = librarySourcePresentationSection(
        source,
        sourceHash: hash,
      );
      expect(displayed.blocks.length, source.blocks.length);
      for (var i = 0; i < blocks.length; i++) {
        expect(displayed.blocks[i].text, blocks[i].text);
        expect(displayed.blocks[i].kind, blocks[i].kind);
        expect(displayed.blocks[i].bodyOrder, blocks[i].bodyOrder);
        expect(displayed.blocks[i].anchorId, blocks[i].anchorId);
        expect(displayed.blocks[i].referenceCode, blocks[i].referenceCode);
        expect(
          prepareLibraryNarrationText(displayed.blocks[i].text),
          prepareLibraryNarrationText(blocks[i].text),
        );
      }
      expect(displayed.blocks[1].className, contains('center'));
      expect(
        libraryEpubContinuationDisplayCode(displayed.blocks[1]),
        'WOR 101.1.1',
      );
      expect(
        displayed.blocks[3].html,
        contains('<strong>An Important Question.</strong>-'),
      );
      expect(blocks[3].html, isNot(contains('<strong>')));
      expect(displayed.paragraphs, source.paragraphs);
      expect(
        librarySourcePresentationSection(
          displayed,
          sourceHash: hash,
        ).blocks[3].html,
        displayed.blocks[3].html,
      );
      expect(
        librarySourcePresentationSection(source, sourceHash: 'unrecognized'),
        same(source),
      );
      const chapterSeven = LibraryBookSection(
        spineIndex: 29,
        entryName: 'oebps/content29.xhtml',
        title: 'Union with Christ',
        paragraphs: [],
        blocks: blocks,
      );
      expect(
        librarySourcePresentationSection(chapterSeven, sourceHash: hash),
        same(chapterSeven),
      );
    },
  );

  test(
    'canonical run-in emphasis crosses styled nodes without altering offsets',
    () {
      const text = 'An Important Question.-“Shall we continue?”';
      final source = canonical(
        text: text,
        nodes: [
          {'type': 'text', 'text': 'An '},
          {
            'type': 'text',
            'text': 'Important ',
            'marks': ['italic'],
          },
          {'type': 'text', 'text': 'Question.-“Shall we continue?”'},
        ],
      );
      final rendered = librarySourcePresentationBlock(source, sourceHash: hash);
      expect(libraryFormattedVisibleText(rendered.formatted.nodes), text);
      expect(rendered.id, source.id);
      expect(rendered.displayOrder, source.displayOrder);
      expect(rendered.sourceRefcode, source.sourceRefcode);
      expect(rendered.contentHash, source.contentHash);
      expect(rendered.sourceAnchor, source.sourceAnchor);
      expect(
        rendered.formatted.nodes[1]['marks'],
        containsAll(['italic', 'bold']),
      );
      expect(rendered.formatted.nodes.last['text'], '-“Shall we continue?”');
      expect(rendered.formatted.nodes.last['marks'], isNull);
      expect(
        librarySourcePresentationBlock(
          rendered,
          sourceHash: hash,
        ).formattedContent,
        rendered.formattedContent,
      );
    },
  );

  test(
    'canonical continuation toggles with ref codes and stays out of speech',
    () {
      final source = canonical(text: 'Union with Christ', heading: true);
      final rendered = librarySourcePresentationBlock(source, sourceHash: hash);
      expect(rendered.sourceRefcode, isNull);
      expect(rendered.formatted.alignment, 'center');
      expect(
        canonicalInlineReferenceCode(rendered, visible: true),
        'WOR 101.1.1',
      );
      expect(canonicalInlineReferenceCode(rendered, visible: false), isNull);
      String visible(bool show) => TextSpan(
        children: canonicalInlineTextSpans(
          block: rendered,
          formatted: rendered.formatted,
          bodyStyle: const TextStyle(),
          referenceStyle: const TextStyle(),
          showReferenceCode: show,
        ),
      ).toPlainText();
      expect(visible(false), 'Union with Christ');
      expect(visible(true), 'Union with Christ WOR 101.1.1');
      expect(prepareLibraryNarrationText(visible(true)), 'Union with Christ');
      expect(source.formatted.metadata, isEmpty);
      expect(canonicalInlineReferenceCode(source, visible: true), isNull);
      expect(
        librarySourcePresentationBlock(source, sourceHash: 'unrecognized'),
        same(source),
      );
    },
  );
}
