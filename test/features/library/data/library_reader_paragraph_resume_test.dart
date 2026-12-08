import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/library_reader_opening.dart';
import 'package:studybible2/features/reader/data/commentary_research_library_service.dart';

void main() {
  const blocks = [
    LibraryBookBlock(
      kind: 'heading',
      html: '',
      text: 'Chapter 14',
      bodyOrder: 0,
    ),
    LibraryBookBlock(kind: 'paragraph', html: '', text: 'First', bodyOrder: 1),
    LibraryBookBlock(kind: 'paragraph', html: '', text: 'Second', bodyOrder: 2),
    LibraryBookBlock(
      kind: 'paragraph',
      html: '',
      text: 'Saved reading paragraph',
      bodyOrder: 3,
      anchorId: 'saved',
    ),
  ];
  test(
    'saved third paragraph resumes past chapter heading and first paragraph',
    () {
      expect(
        libraryReaderSavedBlockIndex(blocks: blocks, paragraphIndex: 3),
        3,
      );
    },
  );
  test('stable anchor wins when an old numeric position points elsewhere', () {
    expect(
      libraryReaderSavedBlockIndex(
        blocks: blocks,
        anchorId: 'saved',
        paragraphIndex: 1,
      ),
      3,
    );
  });
  test(
    'paragraph ordinal fallback excludes headings in unnumbered content',
    () {
      const unnumbered = [
        LibraryBookBlock(kind: 'heading', html: '', text: 'Chapter'),
        LibraryBookBlock(kind: 'paragraph', html: '', text: 'First'),
        LibraryBookBlock(kind: 'paragraph', html: '', text: 'Saved'),
      ];
      expect(
        libraryReaderSavedBlockIndex(blocks: unnumbered, paragraphIndex: 2),
        2,
      );
    },
  );
  test('missing saved identity does not choose an unrelated block', () {
    expect(
      libraryReaderSavedBlockIndex(blocks: blocks, paragraphIndex: 99),
      isNull,
    );
  });
}
