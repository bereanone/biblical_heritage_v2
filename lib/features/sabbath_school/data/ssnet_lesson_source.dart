import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

typedef SsnetWeek = ({DateTime start, Uri texts, String? title});
typedef SsnetQuarter = ({DateTime calendarStart, List<SsnetWeek> weeks});
typedef SsnetDay = ({DateTime date, List<String> references, bool weekly});

class SsnetLessonSource {
  SsnetLessonSource({Future<String> Function(Uri)? fetch})
    : _fetch = fetch ?? _getPage;

  static final _archive = Uri.https(
    'ssnet.org',
    '/study-guides/lesson-archives/',
  );
  static const _days = [
    'saturday',
    'sunday',
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
  ];
  final Future<String> Function(Uri) _fetch;
  final _pendingWeeks = <SsnetWeek, Future<List<SsnetDay>>>{};
  final _pendingQuarters = <DateTime, Future<SsnetQuarter?>>{};

  Future<SsnetQuarter?> quarter(DateTime start) async {
    if (_pendingQuarters[start] case final existing?) return existing;
    final job = _loadQuarter(start);
    _pendingQuarters[start] = job;
    try {
      return await job;
    } finally {
      _pendingQuarters.remove(start);
    }
  }

  Future<SsnetQuarter?> _loadQuarter(DateTime start) async {
    final number = (start.month + 2) ~/ 3;
    final label = RegExp(
      '^'
      '${start.year}\\s+Q$number\\b',
      caseSensitive: false,
    );
    final slug = RegExp('/${start.year}-q$number(?:-|/)');
    Uri? findQuarter(Document page, Uri base) {
      for (final anchor in page.querySelectorAll('a[href]')) {
        final link = _link(anchor, base);
        if (link != null &&
            (label.hasMatch(anchor.text.trim()) || slug.hasMatch(link.path))) {
          return link;
        }
      }
      return null;
    }

    final archive = html.parse(await _fetch(_archive));
    var link = findQuarter(archive, _archive);
    if (link == null && start.isBefore(DateTime.now())) {
      final decade = (start.year ~/ 10) * 10;
      final archivePath = '$decade-${decade + 9}';
      final decadeLink = archive
          .querySelectorAll('a[href]')
          .map((anchor) => _link(anchor, _archive))
          .whereType<Uri>()
          .where((uri) => uri.path.endsWith('/$archivePath/'))
          .firstOrNull;
      if (decadeLink != null) {
        link = findQuarter(html.parse(await _fetch(decadeLink)), decadeLink);
      }
    }
    if (link == null) return null;
    final page = html.parse(await _fetch(link));
    final weeks = <SsnetWeek>[];
    for (final row in page.querySelectorAll('tr')) {
      final cells = row.children
          .where((node) => node.localName == 'td')
          .toList();
      if (cells.length < 3) continue;
      final links = cells
          .take(cells.length - 1)
          .expand((cell) => cell.querySelectorAll('a[href]'))
          .toList();
      final texts = links
          .where(
            (anchor) => RegExp(
              r'^(?:Bible\s+)?Texts$',
              caseSensitive: false,
            ).hasMatch(anchor.text.trim()),
          )
          .firstOrNull;
      final textLink = texts == null ? null : _link(texts, link);
      if (textLink == null) continue;
      final dates = _monthDay.allMatches(cells.last.text).toList();
      if (dates.isEmpty) {
        throw const FormatException('SSNet lesson date missing');
      }
      final day = _tableDate(dates.first, start);
      if (day.weekday != DateTime.saturday ||
          day.isBefore(start.subtract(const Duration(days: 7))) ||
          !day.isBefore(DateTime.utc(start.year, start.month + 3)) ||
          (dates.length > 1 &&
              _tableDate(dates.last, start) !=
                  day.add(const Duration(days: 6)))) {
        throw const FormatException('Invalid SSNet lesson week dates');
      }
      final title = links
          .takeWhile((anchor) => anchor != texts)
          .lastOrNull
          ?.text
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');
      weeks.add((
        start: day,
        texts: textLink,
        title: title?.isNotEmpty == true ? title : null,
      ));
    }
    weeks.sort((a, b) => a.start.compareTo(b.start));
    if (weeks.isEmpty ||
        weeks.map((week) => week.start).toSet().length != weeks.length) {
      throw const FormatException('SSNet quarter has no usable weekly index');
    }
    return (calendarStart: start, weeks: weeks);
  }

  Future<List<SsnetDay>> readWeek(SsnetWeek week) async {
    if (_pendingWeeks[week] case final existing?) return existing;
    final job = _loadWeek(week);
    _pendingWeeks[week] = job;
    try {
      return await job;
    } finally {
      _pendingWeeks.remove(week);
    }
  }

  Future<List<SsnetDay>> _loadWeek(SsnetWeek week) async {
    final page = html.parse(await _fetch(week.texts));
    final readings = <List<String>>[];
    for (final (offset, name) in _days.indexed) {
      final section = page.getElementById('day-$name');
      if (section == null) {
        throw const FormatException('SSNet day section missing');
      }
      final date = week.start.add(Duration(days: offset));
      final dateLabel =
          section.querySelector('.daily-title-bar .text-end')?.text ?? '';
      if (_monthDay.firstMatch(dateLabel) case final published?) {
        if (_tableDate(published, date) != date) {
          throw const FormatException(
            'SSNet Bible-text page has a different date',
          );
        }
      }
      readings.add(
        {
          for (final heading in section.querySelectorAll('.bible-reference h5'))
            if (heading.text.trim().isNotEmpty)
              heading.text.trim().replaceAll(RegExp(r'\s+'), ' '),
        }.toList(),
      );
    }
    final opening = readings.first;
    if (opening.isEmpty) {
      throw const FormatException('SSNet weekly readings missing');
    }
    // The companion lists the weekly readings first, then the memory text
    // and any additional passages from the opening day's lesson.
    final memory = page.querySelector('.memory-text')?.text ?? '';
    final memoryCite = RegExp(
      r'\(([^()]+)\)[.\s]*$',
    ).firstMatch(memory.trim())?[1];
    String citationKey(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final boundary = memoryCite == null
        ? -1
        : opening.indexWhere((reference) {
            final key = citationKey(reference);
            final memoryKey = citationKey(memoryCite);
            // Ignore the translation suffix while requiring a complete locator.
            return key.isNotEmpty &&
                memoryKey.startsWith(key) &&
                !RegExp(r'^\d').hasMatch(memoryKey.substring(key.length));
          });
    final weekly = boundary > 0 ? opening.sublist(0, boundary) : opening;
    return [
      for (final (offset, refs) in readings.indexed)
        (
          date: week.start.add(Duration(days: offset)),
          references: refs.isEmpty ? weekly : refs,
          weekly: refs.isEmpty,
        ),
    ];
  }

  static final _monthDay = RegExp(
    r'\b(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s*(\d{1,2})\b',
    caseSensitive: false,
  );
  static DateTime _tableDate(RegExpMatch match, DateTime near) {
    const months = [
      'jan',
      'feb',
      'mar',
      'apr',
      'may',
      'jun',
      'jul',
      'aug',
      'sep',
      'oct',
      'nov',
      'dec',
    ];
    final month = months.indexOf(match[1]!.substring(0, 3).toLowerCase()) + 1;
    final day = int.parse(match[2]!);
    final year =
        near.year +
        (month - near.month > 6
            ? -1
            : near.month - month > 6
            ? 1
            : 0);
    final date = DateTime.utc(year, month, day);
    if (date.month != month) {
      throw const FormatException('Invalid SSNet calendar date');
    }
    return date;
  }

  static Uri? _link(Element anchor, Uri base) {
    final href = anchor.attributes['href'];
    return href == null ? null : _trusted(base.resolve(href));
  }

  static Uri? _trusted(Uri link) {
    if (link.scheme != 'https' ||
        (link.host != 'ssnet.org' && link.host != 'www.ssnet.org') ||
        link.port != 443 ||
        link.userInfo.isNotEmpty) {
      return null;
    }
    return link.removeFragment();
  }

  static Future<String> _getPage(Uri url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      return await (() async {
        var current = url;
        for (var redirects = 0; redirects < 4; redirects++) {
          final request = await client.getUrl(current);
          request.followRedirects = false;
          request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
          final response = await request.close();
          if (response.isRedirect) {
            final location = response.headers.value(HttpHeaders.locationHeader);
            final next = location == null
                ? null
                : _trusted(current.resolve(location));
            if (next == null) {
              throw const FormatException('Unexpected SSNet redirect');
            }
            await response.drain<void>();
            current = next;
            continue;
          }
          if (response.statusCode != HttpStatus.ok) {
            throw HttpException('SSNet returned ${response.statusCode}');
          }
          final bytes = <int>[];
          await for (final chunk in response) {
            if (bytes.length + chunk.length > 4 * 1024 * 1024) {
              throw const FormatException('SSNet page too large');
            }
            bytes.addAll(chunk);
          }
          return utf8.decode(bytes, allowMalformed: true);
        }
        throw const FormatException('Too many SSNet redirects');
      })().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }
}
