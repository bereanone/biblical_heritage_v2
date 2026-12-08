import 'dart:convert';
import 'dart:io';

import 'journal_repository.dart';

class JournalLesson {
  const JournalLesson({
    required this.title,
    required this.html,
    required this.verses,
    this.weeklyTitle,
  });

  final String title;
  final String html;
  final Map<String, String> verses;
  final String? weeklyTitle;

  factory JournalLesson.fromJson(Map<String, dynamic> data) {
    final title = data['title'];
    final body = data['content'];
    if (title is! String ||
        title.trim().isEmpty ||
        body is! String ||
        body.trim().isEmpty) {
      throw const FormatException('The daily lesson has no reading.');
    }
    final resources = (data['resources'] as List? ?? [])
        .whereType<Map<String, dynamic>>();
    final lessonHtml = StringBuffer(body);
    const escape = HtmlEscape();
    final verses = _kjvVerses(data);
    for (final resource in resources) {
      final resourceTitle = resource['title'];
      final content = resource['content'];
      if (resourceTitle is! String || content is! String) continue;
      lessonHtml.write(
        '<section><hr><h2>${escape.convert(resourceTitle)}</h2>$content</section>',
      );
      verses.addAll(_kjvVerses(resource));
    }
    return JournalLesson(
      title: title,
      html: lessonHtml.toString(),
      weeklyTitle: data['weekly_title'] as String?,
      verses: verses,
    );
  }

  static Map<String, String> _kjvVerses(Map<String, dynamic> data) {
    final translations = data['bible'] as List? ?? [];
    final kjv = translations.whereType<Map>().firstWhere(
      (item) => item['name'] == 'KJV',
      orElse: () => const {},
    );
    final verses = kjv['verses'];
    return {
      if (verses is Map)
        for (final MapEntry(:key, :value) in verses.entries)
          if (key is String && value is String) key: value,
    };
  }
}

typedef _LessonLocation = ({
  String quarter,
  String week,
  String day,
  String? weeklyTitle,
});

/// The Quarterly updater and Journal both use this archive of daily readings.
class JournalLessonRepository {
  JournalLessonRepository(
    this.repository, {
    Future<String> Function(Uri)? fetch,
  }) : _fetch = fetch ?? _download;

  static final instance = JournalLessonRepository(JournalRepository.instance);
  static const _host = 'sabbath-school.adventech.io';
  final JournalRepository repository;
  final Future<String> Function(Uri) _fetch;
  final _quarters = <String, Future<List<Map<String, dynamic>>>>{};
  final _quarterChecks = <String, DateTime>{};
  final _pending = <DateTime, Future<JournalLesson>>{};
  Future<void> _downloadQueue = Future.value();

  Future<List<({DateTime date, String title})>> archive() =>
      repository.archivedLessonReadings();

  Future<void> prefetch(Iterable<DateTime> dates) {
    _downloadQueue = _downloadQueue.then((_) async {
      Set<(int, int, int)> savedDates;
      try {
        savedDates = {
          for (final entry in await archive())
            (entry.date.year, entry.date.month, entry.date.day),
        };
      } catch (_) {
        return;
      }
      for (final date in dates) {
        if (!savedDates.contains((date.year, date.month, date.day))) {
          try {
            await load(date);
          } on FormatException {
            // An unpublished day does not prevent later dates from being saved.
            continue;
          } catch (_) {
            // Resume on the next scheduled refresh if the service is unreachable.
            break;
          }
        }
        if (date.weekday == DateTime.friday) {
          try {
            await _archiveFridayResources(date);
          } catch (_) {
            // A companion resource can be retried separately from the reading.
          }
        }
      }
    });
    return _downloadQueue;
  }

  static DateTime? _publishedDate(Object? date) {
    if (date is! String) return null;
    final parts = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(date);
    if (parts == null) return null;
    final day = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final result = DateTime.utc(int.parse(parts[3]!), month, day);
    return result.day == day && result.month == month ? result : null;
  }

  static String _quarterKey(DateTime start) =>
      '${start.year}-${((start.month - 1) ~/ 3 + 1).toString().padLeft(2, '0')}';

  static Uri _uri(String path) =>
      Uri.https(_host, '/api/v1/en/quarterlies/$path');

  Future<List<Map<String, dynamic>>> _weeks(String quarter) async {
    try {
      final now = DateTime.now();
      final previous = _quarterChecks[quarter];
      if (previous != null &&
          now.difference(previous) >= const Duration(hours: 1)) {
        _quarters.remove(quarter);
      }
      return await _quarters.putIfAbsent(quarter, () async {
        _quarterChecks[quarter] = now;
        final body =
            jsonDecode(await _fetch(_uri('$quarter/index.json'))) as Map;
        return (body['lessons'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      });
    } catch (_) {
      _quarters.remove(quarter);
      rethrow;
    }
  }

  Future<JournalLesson> load(DateTime date) async {
    final target = DateTime.utc(date.year, date.month, date.day);
    if (_pending[target] case final pending?) return pending;
    final job = _load(target);
    _pending[target] = job;
    try {
      return await job;
    } finally {
      _pending.remove(target);
    }
  }

  Future<JournalLesson> _load(DateTime target) async {
    final key = target.toIso8601String().substring(0, 10);
    final cached = await repository.savedLessonReading(key);
    if (cached != null) {
      return JournalLesson.fromJson(jsonDecode(cached) as Map<String, dynamic>);
    }

    final (quarter: quarter, week: week, day: day, weeklyTitle: weeklyTitle) =
        await _locate(target);
    final uri = _uri('$quarter/lessons/$week/days/$day/read/index.json');
    final raw = await _fetch(uri);
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (_publishedDate(data['date']) != target) {
      throw const FormatException('The lesson returned a different date.');
    }
    if (weeklyTitle != null) data['weekly_title'] = weeklyTitle;
    final lesson = JournalLesson.fromJson(data);
    await repository.saveLessonReading(key, lesson.title, jsonEncode(data));
    return lesson;
  }

  Future<void> _archiveFridayResources(DateTime date) async {
    final key = date.toIso8601String().substring(0, 10);
    final saved = await repository.savedLessonReading(key);
    if (saved == null) return;
    final data = jsonDecode(saved) as Map<String, dynamic>;
    if (data.containsKey('resources')) return;
    final location = await _locate(date);
    final base = '${location.quarter}/lessons/${location.week}';
    final weekly = jsonDecode(await _fetch(_uri('$base/index.json'))) as Map;
    final resources = <Map<String, dynamic>>[];
    for (final entry in (weekly['days'] as List).whereType<Map>()) {
      final id = entry['id'];
      if (id is! String ||
          !RegExp(r'^[a-z][a-z0-9-]*$').hasMatch(id) ||
          _publishedDate(entry['date']) != date) {
        continue;
      }
      final uri = _uri('$base/days/$id/read/index.json');
      final resource = jsonDecode(await _fetch(uri)) as Map<String, dynamic>;
      if (_publishedDate(resource['date']) != date || resource['id'] != id) {
        throw const FormatException(
          'The resource has a different lesson date.',
        );
      }
      JournalLesson.fromJson(resource);
      resources.add(resource);
    }
    data['resources'] = resources;
    await repository.saveLessonReading(
      key,
      data['title'] as String,
      jsonEncode(data),
    );
  }

  Future<_LessonLocation> _locate(DateTime target) async {
    final start = DateTime.utc(target.year, ((target.month - 1) ~/ 3) * 3 + 1);
    final next = DateTime.utc(start.year, start.month + 3);
    for (final quarter in [
      _quarterKey(start),
      if (next.difference(target).inDays <= 7) _quarterKey(next),
      if (target.difference(start).inDays < 7)
        _quarterKey(DateTime.utc(start.year, start.month - 3)),
    ]) {
      for (final week in await _weeks(quarter)) {
        final first = _publishedDate(week['start_date']);
        final last = _publishedDate(week['end_date']);
        final id = week['id'];
        if (first == null ||
            last == null ||
            last.difference(first).inDays != 6 ||
            target.isBefore(first) ||
            target.isAfter(last) ||
            id is! String ||
            !RegExp(r'^\d{2}$').hasMatch(id)) {
          continue;
        }
        final offset = target.difference(first).inDays + 1;
        return (
          quarter: quarter,
          week: id,
          day: offset.toString().padLeft(2, '0'),
          weeklyTitle: week['title'] as String?,
        );
      }
    }
    throw const FormatException('No daily lesson was published for this date.');
  }

  static Future<String> _download(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      return await (() async {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        final response = await request.close();
        if (response.statusCode == HttpStatus.notFound) {
          if (uri.pathSegments.length == 6) return '{"lessons":[]}';
          throw const FormatException(
            'The daily lesson has not been published.',
          );
        }
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException(
            'Daily lesson returned ${response.statusCode}.',
            uri: uri,
          );
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024) {
            throw const FormatException('The lesson response was too large.');
          }
          bytes.addAll(chunk);
        }
        return utf8.decode(bytes);
      })().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }
}
