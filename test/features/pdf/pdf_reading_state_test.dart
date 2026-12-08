import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/pdf_reading_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reader state safely restores valid pages, bookmarks and layout', () {
    final state = PdfReadingState.decode(
      '{"page":500,"bookmarks":[4,-2,4,500,"bad"],"layout":"facing"}',
    ).forPageCount(40);
    expect(state.page, 40);
    expect(state.bookmarks, [4]);
    expect(state.layout, PdfReadingLayout.facing);
    expect(PdfReadingState.decode(state.encode()).bookmarks, [4]);
    for (final bad in [null, 'broken', '[]', '{"bookmarks":false}']) {
      expect(PdfReadingState.decode(bad).page, 1);
    }
    expect(
      PdfReadingState.decode('{"layout":"future"}').layout,
      PdfReadingLayout.continuous,
    );
  });
  test(
    'last write wins and another PDF keeps its own reading position',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = PdfReadingStore('/books/one.pdf'),
          second = PdfReadingStore('/books/two.pdf');
      final early = first.save(const PdfReadingState(page: 3));
      final latest = first.save(
        const PdfReadingState(
          page: 12,
          bookmarks: [3, 12],
          layout: PdfReadingLayout.horizontal,
        ),
      );
      await Future.wait([
        early,
        latest,
        second.save(const PdfReadingState(page: 7)),
      ]);
      expect((await first.load()).page, 12);
      expect((await first.load()).bookmarks, [3, 12]);
      expect((await second.load()).page, 7);
    },
  );
}
