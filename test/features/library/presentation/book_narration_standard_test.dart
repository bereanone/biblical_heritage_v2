import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/library_narration_text.dart';

void main() {
  test('historical citation aliases expand in prose, tables and footnotes', () {
    const cases = {
      'Gen, 46:27': 'Genesis chapter forty-six verse twenty-seven',
      'Lev.. 7:15,16': 'Leviticus chapter seven verses fifteen and sixteen',
      'I Samuel 1:24; 2:1-10':
          'First Samuel chapter one verse twenty-four and chapter two verses one through ten',
      'Hebrew 12:23': 'Hebrews chapter twelve verse twenty-three',
      'Judith 13:6-14': 'Judith chapter thirteen verses six through fourteen',
      '2 Maccabees 2:1-8':
          'Second Maccabees chapter two verses one through eight',
    };
    for (final entry in cases.entries) {
      expect(prepareLibraryNarrationText(entry.key), entry.value);
    }
    const prose = 'The Hebrew text and the history of Judith are discussed.';
    expect(prepareLibraryNarrationText(prose), prose);
  });
  test(
    'Cross table chapter ranges and references before prose dashes expand',
    () {
      for (final label in ['Chap.', 'chap.', 'Chapter', 'Chapters']) {
        expect(
          prepareLibraryNarrationText('Built by Solomon, 2 Chron. $label 2-5'),
          'Built by Solomon, Second Chronicles chapters two through five',
        );
      }
      for (final dash in ['-', '–', '—']) {
        expect(
          prepareLibraryNarrationText('The work of Rev. 7:1${dash}4-arose.'),
          'The work of Revelation chapter seven verses one through four-arose.',
        );
      }
      for (final source in ['Rev. 7:1-4:2', 'Rev. 7:1-']) {
        expect(prepareLibraryNarrationText(source), source);
      }
    },
  );
  test('every library book uses full month names for source dates', () {
    const months = {
      'Jan.': 'January',
      'Feb.': 'February',
      'Mar.': 'March',
      'Apr.': 'April',
      'May': 'May',
      'Jun.': 'June',
      'Jul.': 'July',
      'Aug.': 'August',
      'Sep.': 'September',
      'Sept.': 'September',
      'Oct.': 'October',
      'Nov.': 'November',
      'Dec.': 'December',
    };
    for (final entry in months.entries) {
      final source = 'Review, ${entry.key} 1, 1898.';
      expect(
        prepareLibraryNarrationText(source),
        'Review, ${entry.value} first, eighteen ninety-eight.',
      );
      expect(source, contains(entry.key));
    }
    expect(
      prepareLibraryNarrationText('Oct. 18, 1898'),
      'October eighteenth, eighteen ninety-eight',
    );
    expect(
      prepareLibraryNarrationText('Nov. 29, 1898'),
      'November twenty-ninth, eighteen ninety-eight',
    );
  });
  test('ranges and a following chapter retain through, chapter and verse', () {
    expect(
      prepareLibraryNarrationText('Rev. 4:2-4; 5:11'),
      'Revelation chapter four verses two through four and chapter five verse eleven',
    );
    for (final dash in ['-', '–', '—']) {
      expect(
        prepareLibraryNarrationText('Ps. 33:6${dash}9'),
        contains('chapter thirty-three verses six through nine'),
      );
    }
    expect(
      prepareLibraryNarrationText('Psalm 51:1-14'),
      contains('chapter fifty-one verses one through fourteen'),
    );
    expect(
      prepareLibraryNarrationText('Eph. 4:7'),
      'Ephesians chapter four verse seven',
    );
  });
  test(
    'shared speech preparation preserves prose and rejects invalid dates',
    () {
      for (final source in [
        'Feb. 30, 1898',
        'Nov. 31, 1898',
        'An ordinary sentence, with its parenthetical phrase, continues.',
      ]) {
        expect(prepareLibraryNarrationText(source), source);
      }
      const valid = 'October eighteenth, eighteen ninety-eight';
      expect(prepareLibraryNarrationText(valid), valid);
    },
  );
}
