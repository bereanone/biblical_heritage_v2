import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/sabbath_school/data/adult_lesson_repository.dart';

import 'adult_lesson_repository_test.dart' show archive, index, readings;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final calls = <String>[];
  var online = true;
  var published = false;
  var failNext = false;

  AdultLessonRepository repository() => AdultLessonRepository(
    fetch: (uri) async {
      calls.add(uri.path);
      if (!online) throw const SocketException('offline');
      return switch (uri.path) {
        archive =>
          '<a href="/current/">2026 Q4: Title</a>'
              '${published ? '<a href="/next/">2027 Q1: Title</a>' : ''}',
        '/current/' => index('October 31', 'Nov 6', 'current'),
        '/next/' when failNext => throw const HttpException('503'),
        '/next/' => index('December 26', 'January 1', 'next'),
        '/readings/current' => readings('Luke 2:1'),
        '/readings/next' => readings(
          'Luke 3:1',
        ).replaceFirst('October 31', 'December 26'),
        _ => throw StateError('Unexpected URL $uri'),
      };
    },
  );

  setUp(() {
    calls.clear();
    online = true;
    published = false;
    failNext = false;
  });

  final friday = DateTime(2026, 11, 6);
  final firstNextSunday = DateTime.utc(2026, 12, 27);
  final t0 = DateTime(2026, 11, 6, 9);

  test('fetches the next quarter only once it is published, then never '
      'again, across restarts', () async {
    final repo = repository();
    await repo.refresh(friday);
    await repo.preloadQuarter();
    calls.clear();

    await repo.prefetchNextQuarter(friday, now: t0);
    expect(calls, [archive], reason: 'probe only; not published yet');
    expect(await repo.saved(firstNextSunday), isNull);

    calls.clear();
    published = true;
    await repo.prefetchNextQuarter(
      friday,
      now: t0.add(const Duration(hours: 1)),
    );
    expect(calls, isEmpty, reason: 'persisted probe spacing');

    await repo.prefetchNextQuarter(
      friday,
      now: t0.add(const Duration(hours: 7)),
    );
    expect(calls, [archive, '/next/', '/readings/next']);
    expect((await repo.saved(firstNextSunday))?.references, ['Luke 3:1']);

    calls.clear();
    await repo.prefetchNextQuarter(
      friday,
      now: t0.add(const Duration(days: 2)),
    );
    await repository().prefetchNextQuarter(
      friday,
      now: t0.add(const Duration(days: 3)),
    );
    expect(calls, isEmpty, reason: 'a saved quarter is not refetched');
  });

  test(
    'a temporary source failure is retried at the next allowed probe',
    () async {
      published = true;
      failNext = true;
      final repo = repository();
      await repo.prefetchNextQuarter(friday, now: t0);
      expect(await repo.saved(firstNextSunday), isNull);

      failNext = false;
      calls.clear();
      await repo.prefetchNextQuarter(
        friday,
        now: t0.add(const Duration(hours: 2)),
      );
      expect(calls, isEmpty);
      await repo.prefetchNextQuarter(
        friday,
        now: t0.add(const Duration(hours: 6)),
      );
      expect((await repo.saved(firstNextSunday))?.references, ['Luke 3:1']);
    },
  );

  test('rolls over by printed study dates, keeps older quarters, and reads '
      'offline from the cache', () async {
    published = true;
    final repo = repository();
    await repo.refresh(friday);
    await repo.prefetchNextQuarter(friday, now: t0);
    await repo.preloadQuarter();

    // Dec 27 is in calendar Q4, but SSNet prints it in the 2027 Q1 guide.
    final rolled = await repository().loadDate(firstNextSunday);
    expect(rolled.references, ['Luke 3:1']);

    online = false;
    final offline = repository();
    await expectLater(
      offline.refresh(firstNextSunday),
      throwsA(isA<SocketException>()),
    );
    expect((await offline.saved(firstNextSunday))?.references, ['Luke 3:1']);
    expect(
      (await offline.saved(DateTime(2026, 11, 1)))?.references,
      ['Luke 2:1'],
      reason: 'the previous quarter stays available',
    );
    expect(
      (await offline.lastSavedTexts(DateTime(2027, 1, 1)))?.date,
      DateTime.utc(2027, 1, 1),
    );
  });

  test('checks run only after the user has opted in', () async {
    published = true;
    final repo = repository();
    addTearDown(repo.stopUpdates);
    await repo.syncIfEnabled();
    await repo.preloadQuarter();
    expect(calls, isEmpty);
  });
}
