import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/sabbath_school/data/adult_lesson_repository.dart';

const archive = '/study-guides/lesson-archives/';

String index(String opening, String ending, String slug) =>
    '''
<table><tr>
<td>1</td><td><a href="student.html">Lesson title</a></td>
<td><a href="/readings/$slug">Bible Texts</a></td>
<td><span>$opening</span>–<span>$ending</span></td>
</tr></table>
''';

String readings(String sunday) =>
    '''
<blockquote class="memory-text">Memory (Romans 15:4, NKJV)</blockquote>
<div id="day-saturday">
  <div class="daily-title-bar"><div class="text-end">October 31</div></div>
  <div class="bible-reference"><h5>Mark 3:1</h5><p>External Bible text</p></div>
  <div class="bible-reference"><h5>Romans 15:4</h5></div>
  <div class="bible-reference"><h5>John 1:1</h5></div>
</div>
<div id="day-sunday"><div class="bible-reference"><h5>$sunday</h5></div></div>
<div id="day-monday"></div><div id="day-tuesday"></div>
<div id="day-wednesday"></div><div id="day-thursday"></div>
<div id="day-friday"></div>
<div id="day-teacher"><div class="bible-reference"><h5>Jude 1</h5></div></div>
''';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'follows updated SSNet links and preserves saved references offline',
    () async {
      final calls = <String>[];
      var online = true;
      var revised = false;
      var nextPublished = false;
      final repo = AdultLessonRepository(
        fetch: (uri) async {
          calls.add(uri.path);
          if (!online) throw const SocketException('offline');
          return switch (uri.path) {
            archive =>
              '''
<a href="${revised ? '/updated-quarter/' : '/published-quarter/'}">2026 Q4: Title</a>
${nextPublished ? '<a href="/future-quarter/">2027 Q1: Title</a>' : ''}
''',
            '/published-quarter/' => index(
              'October 31',
              'Nov 6',
              'first-location',
            ),
            '/updated-quarter/' => index('October 31', 'Nov 6', 'new-location'),
            '/future-quarter/' => index('December 26', 'January 1', 'future'),
            '/readings/first-location' => readings('Luke 2:1'),
            '/readings/new-location' => readings('Luke 2:2'),
            _ => throw StateError('Unexpected URL $uri'),
          };
        },
      );
      await repo.syncIfEnabled();
      expect(calls, isEmpty);
      final friday = DateTime(2026, 11, 6);
      final sunday = DateTime(2026, 11, 1);
      final day = await repo.refresh(friday);
      expect(day.references, ['Mark 3:1']);
      expect(day.usesWeeklyReadings, isTrue);
      expect(day.weeklyTitle, 'Lesson title');
      expect((await repo.saved(sunday))?.references, ['Luke 2:1']);
      expect(calls, [
        archive,
        '/published-quarter/',
        '/readings/first-location',
      ]);

      revised = true;
      nextPublished = true;
      expect((await repo.refresh(sunday)).references, ['Luke 2:2']);
      expect(
        await repo.nextPublishedQuarter(friday),
        DateTime.utc(2026, 12, 26),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('adult_sabbath_school_day_v1_2026-11-01'),
        '{"date":"2026-11-01","references":["Luke 2:2"],"title":"Lesson title"}',
      );

      online = false;
      await expectLater(repo.refresh(friday), throwsA(isA<SocketException>()));
      expect((await repo.saved(friday))?.references, ['Mark 3:1']);
      expect((await repo.saved(friday))?.weeklyTitle, 'Lesson title');
      expect(
        (await repo.lastSavedTexts(friday))?.date,
        DateTime.utc(2026, 11, 6),
      );
    },
  );

  test(
    'automatic refresh is enabled only by the first user activation',
    () async {
      SharedPreferences.setMockInitialValues({
        'adult_sabbath_school_updates_enabled': true,
      });
      var calls = 0;
      final repo = AdultLessonRepository(
        fetch: (_) async {
          calls++;
          throw const SocketException('offline');
        },
      );
      addTearDown(repo.stopUpdates);
      await repo.syncIfEnabled();
      expect(calls, 0);
      await repo.enableUpdates();
      await repo.syncIfEnabled();
      expect(calls, 1);
    },
  );
}
