import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/canonical_spoken_line.dart';

void main() {
  test(
    'matches exact source words through wrapped scan lines and display references',
    () {
      const source =
          'The Father wrought\nby his Son. “By him were all things\ncreated.”';
      const rendered =
          'The Father wrought by his Son. “By him were all things created.” PP 34.2';
      for (final word in ['The Father', 'Son', 'created']) {
        expect(
          canonicalRenderedSpeechOffset(
            sourceText: source,
            renderedText: rendered,
            sourceOffset: source.indexOf(word),
          ),
          rendered.indexOf(word),
        );
      }
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: source,
          renderedText: rendered,
          sourceOffset: source.length,
        ),
        rendered.indexOf(' PP 34.2'),
      );
    },
  );
  test(
    'preserves exact UTF16 offsets through display indents and collapsed whitespace',
    () {
      const source = 'A 😀 repeated\n\nword repeated word.';
      const rendered =
          '\u00a0\u00a0\u00a0\u00a0\u00a0A 😀 repeated word repeated word. CIS 1.1';
      final offset = source.lastIndexOf('repeated');
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: source,
          renderedText: rendered,
          sourceOffset: offset,
        ),
        rendered.lastIndexOf('repeated'),
      );
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: source,
          renderedText: rendered,
          sourceOffset: 0,
        ),
        5,
      );
    },
  );
  test(
    'rejects nonmatching words or punctuation instead of borrowing a text field',
    () {
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: 'Father and Son.',
          renderedText: 'Father or Son.',
          sourceOffset: 0,
        ),
        isNull,
      );
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: 'Father and Son.',
          renderedText: 'Father and Son?',
          sourceOffset: 0,
        ),
        isNull,
      );
      expect(
        canonicalRenderedSpeechOffset(
          sourceText: '',
          renderedText: 'Unrelated',
          sourceOffset: 0,
        ),
        isNull,
      );
    },
  );
}
