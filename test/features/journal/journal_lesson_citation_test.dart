import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/journal/presentation/journal_lesson_citation.dart';
import 'package:studybible2/features/library/presentation/library_verse_popup.dart';

const _books = [
  BookRecord(bookNumber: 1, bookName: 'Genesis', bookIndex: 1),
  BookRecord(bookNumber: 58, bookName: 'Hebrews', bookIndex: 58),
  BookRecord(bookNumber: 61, bookName: '2 Peter', bookIndex: 61),
];

String _targets(String citation) => parseLibraryCitation(
  lessonPopupCitation(citation),
  _books,
).map((v) => '${v.book}:${v.chapter}:${v.verse}').join(' ');

void main() {
  test('a comma-separated list of books becomes popup passages', () {
    const lesson = 'Hebrews 11:7, 2 Peter 2:5, and Genesis 6:9';
    expect(
      lessonPopupCitation(lesson),
      'Hebrews 11:7; 2 Peter 2:5; Genesis 6:9',
    );
    expect(_targets(lesson), '58:11:7 61:2:5 1:6:9');
    expect(_targets('Gen. 6:9 and Heb. 11:7'), '1:6:9 58:11:7');
  });

  test('verse lists, ranges and translation tags are left alone', () {
    for (final citation in [
      'Gen. 4:26',
      'Gen. 6:5–7',
      'Gen. 4:26, 28',
      'Heb. 11:7; 2 Pet. 2:5',
      'Gen. 6:9, NKJV',
    ]) {
      expect(lessonPopupCitation(citation), citation);
    }
    expect(_targets('Gen. 6:5–7'), '1:6:5 1:6:6 1:6:7');
    expect(_targets('Gen. 4:26, 28'), '1:4:26 1:4:28');
  });
}
