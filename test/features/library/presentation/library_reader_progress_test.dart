import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/library_reader_progress.dart';

void main() {
  test('scrolling persists latest chapter without closing the book', () {
    fakeAsync((clock) {
      var chapter = 5;
      final saved = <int>[];
      final progress = LibraryReaderProgress<int>(
        capture: () => chapter,
        persist: (value) async => saved.add(value),
        onError: (_, _) {},
      );
      chapter = 9;
      progress.schedule();
      chapter = 10;
      progress.schedule();
      clock.elapse(const Duration(milliseconds: 500));
      clock.flushMicrotasks();
      expect(saved, [10]);
      unawaited(progress.close());
      clock.flushMicrotasks();
    });
  });
  test('exit flushes a pending scroll save and cancels its timer', () {
    fakeAsync((clock) {
      final saved = <int>[];
      final progress = LibraryReaderProgress<int>(
        capture: () => 9,
        persist: (value) async => saved.add(value),
        onError: (_, _) {},
      );
      progress.schedule();
      unawaited(progress.close());
      clock.flushMicrotasks();
      expect(saved, [9]);
      clock.elapse(const Duration(seconds: 2));
      clock.flushMicrotasks();
      expect(saved, [9]);
    });
  });
  test(
    'queued snapshots preserve order across rapid chapter changes',
    () async {
      var chapter = 5;
      final saved = <int>[];
      final firstWrite = Completer<void>();
      final progress = LibraryReaderProgress<int>(
        capture: () => chapter,
        persist: (value) async {
          if (value == 5) await firstWrite.future;
          saved.add(value);
        },
        onError: (_, _) {},
      );
      final first = progress.saveNow();
      chapter = 9;
      final second = progress.saveNow();
      chapter = 10;
      final third = progress.close();
      firstWrite.complete();
      await Future.wait([first, second, third]);
      expect(saved, [5, 9, 10]);
    },
  );
  test(
    'inactive owner cannot overwrite another reader and failures recover',
    () async {
      int? chapter;
      final errors = <Object>[];
      final saved = <int>[];
      final progress = LibraryReaderProgress<int>(
        capture: () => chapter,
        persist: (value) async {
          if (value == 5) throw StateError('write failed');
          saved.add(value);
        },
        onError: (error, _) => errors.add(error),
      );
      await progress.saveNow();
      expect(saved, isEmpty);
      chapter = 5;
      await progress.saveNow();
      chapter = 9;
      await progress.close();
      expect(errors, hasLength(1));
      expect(saved, [9]);
    },
  );
}
