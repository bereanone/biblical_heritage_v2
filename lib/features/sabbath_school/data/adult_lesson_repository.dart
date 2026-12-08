import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../journal/data/journal_lesson_repository.dart';
import 'ssnet_lesson_source.dart';

DateTime lessonDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

String _dateKey(DateTime date) =>
    lessonDate(date).toIso8601String().substring(0, 10);

class AdultLessonDay {
  const AdultLessonDay({
    required this.date,
    required this.references,
    this.usesWeeklyReadings = false,
    this.weeklyTitle,
  });

  final DateTime date;
  final List<String> references;
  final bool usesWeeklyReadings;
  final String? weeklyTitle;

  Map<String, Object> toJson() => {
    'date': _dateKey(date),
    'references': references,
    if (usesWeeklyReadings) 'weekly': true,
    'title': ?weeklyTitle,
  };

  factory AdultLessonDay.fromJson(Map<String, dynamic> json) => AdultLessonDay(
    date: lessonDate(DateTime.parse(json['date'] as String)),
    references: List<String>.from(json['references'] as List),
    usesWeeklyReadings: json['weekly'] == true,
    weeklyTitle: json['title'] is String ? json['title'] as String : null,
  );
}

class AdultLessonRepository {
  AdultLessonRepository({
    Future<String> Function(Uri)? fetch,
    JournalLessonRepository? journalReadings,
  }) : _journalReadings = journalReadings,
       _source = SsnetLessonSource(fetch: fetch);

  static final instance = AdultLessonRepository(
    journalReadings: JournalLessonRepository.instance,
  );
  // The user activates the SSNet download from L. Older feed preferences
  // and cached readings remain available without starting a new download.
  static const _enabledKey = 'adult_sabbath_school_ssnet_updates_enabled';
  static const _prefix = 'adult_sabbath_school_day_v1_';
  // Next-quarter discovery survives restarts: '<quarter>|<last probe ms>' and
  // the quarter whose every week is already saved.
  static const _nextProbeKey = 'adult_sabbath_school_next_probe_v1';
  static const _nextCachedKey = 'adult_sabbath_school_next_cached_v1';
  static const nextProbeInterval = Duration(hours: 6);
  final SsnetLessonSource _source;
  final JournalLessonRepository? _journalReadings;
  final _pendingDays = <DateTime, Future<AdultLessonDay>>{};
  final _warming = <DateTime, Future<bool>>{};
  final _loadedQuarters = <DateTime, SsnetQuarter>{};
  final _nextProbes = <DateTime, DateTime>{};
  final _warmingReadings = <DateTime, Future<void>>{};
  final _lastReadingAttempt = <DateTime, DateTime>{};
  Timer? _updateTimer;
  DateTime? _lastOnlineDate;
  Future<void>? _nextPrefetch;

  Future<void> enableUpdates() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, true);
    _startTimer();
  }

  void stopUpdates() {
    _updateTimer?.cancel();
    _updateTimer = null;
  }

  Future<void> syncIfEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_enabledKey) ?? false)) return;
      _startTimer();
      final today = lessonDate(DateTime.now());
      if (_lastOnlineDate != today) {
        await refresh(today);
      } else {
        final quarter = _loadedQuarters.values
            .where(
              (quarter) => quarter.weeks.any((week) => _inWeek(today, week)),
            )
            .firstOrNull;
        if (quarter != null) _warmJournalReadings(quarter, today);
      }
      _nextPrefetch ??= prefetchNextQuarter(
        today,
      ).whenComplete(() => _nextPrefetch = null);
    } on Exception {
      // Keep the saved readings and retry when the app can reach SSNet.
    }
  }

  void _startTimer() {
    _updateTimer ??= Timer.periodic(
      const Duration(minutes: 10),
      (_) => unawaited(syncIfEnabled()),
    );
  }

  Future<AdultLessonDay?> saved(DateTime date) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _dateKey(date);
    final data = prefs.getString('$_prefix$key');
    if (data == null) return null;
    try {
      final day = AdultLessonDay.fromJson(
        jsonDecode(data) as Map<String, dynamic>,
      );
      return _dateKey(day.date) == key ? day : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<AdultLessonDay?> lastSavedTexts(DateTime through) async {
    final prefs = await SharedPreferences.getInstance();
    final dates =
        prefs
            .getKeys()
            .where((key) => key.startsWith(_prefix))
            .map((key) => DateTime.tryParse(key.substring(_prefix.length)))
            .whereType<DateTime>()
            .map(lessonDate)
            .where((date) => !date.isAfter(lessonDate(through)))
            .toList()
          ..sort((a, b) => b.compareTo(a));
    for (final date in dates) {
      final day = await saved(date);
      if (day != null && day.references.isNotEmpty) return day;
    }
    return null;
  }

  Future<AdultLessonDay> refresh(DateTime date) =>
      loadDate(date, refresh: true);

  Future<AdultLessonDay> loadDate(DateTime date, {bool refresh = false}) async {
    final target = lessonDate(date);
    if (_pendingDays[target] case final existing?) return existing;
    final job = _loadDay(target, refresh: refresh);
    _pendingDays[target] = job;
    try {
      return await job;
    } finally {
      _pendingDays.remove(target);
    }
  }

  Future<AdultLessonDay> _loadDay(
    DateTime target, {
    required bool refresh,
  }) async {
    final calendar = _calendarQuarter(target);
    // The study quarter can begin in the last few days of the preceding
    // calendar quarter. SSNet's printed dates decide which week wins.
    final next = DateTime.utc(calendar.year, calendar.month + 3);
    for (final start in [
      calendar,
      if (next.difference(target).inDays <= 7) next,
      if (target.difference(calendar).inDays < 7)
        DateTime.utc(calendar.year, calendar.month - 3),
    ]) {
      final quarter = await _quarter(start, refresh: refresh);
      if (quarter == null) continue;
      for (final week in quarter.weeks) {
        if (!_inWeek(target, week)) continue;
        final days = await _downloadWeek(week);
        _warmJournalReadings(quarter, target);
        final isToday = target == lessonDate(DateTime.now());
        unawaited(
          _warmQuarter(quarter, skip: week, refresh: refresh).then((complete) {
            if (complete && isToday) _lastOnlineDate = target;
          }),
        );
        return days.singleWhere((day) => day.date == target);
      }
    }
    throw const FormatException('SSNet has no student lesson for this date');
  }

  static DateTime _calendarQuarter(DateTime date) =>
      DateTime.utc(date.year, ((date.month - 1) ~/ 3) * 3 + 1);

  static bool _inWeek(DateTime date, SsnetWeek week) =>
      !date.isBefore(week.start) && date.difference(week.start).inDays < 7;

  void _warmJournalReadings(SsnetQuarter quarter, DateTime selected) {
    final readings = _journalReadings;
    final key = quarter.calendarStart;
    final previous = _lastReadingAttempt[key];
    final now = DateTime.now();
    if (readings == null ||
        _warmingReadings.containsKey(key) ||
        (previous != null &&
            now.difference(previous) < const Duration(minutes: 10))) {
      return;
    }
    _lastReadingAttempt[key] = now;
    final dates =
        [
          for (final week in quarter.weeks)
            for (var offset = 0; offset < 7; offset++)
              week.start.add(Duration(days: offset)),
        ]..sort(
          (a, b) => a
              .difference(selected)
              .abs()
              .compareTo(b.difference(selected).abs()),
        );
    _warmingReadings[key] = readings.prefetch(dates).whenComplete(() {
      _warmingReadings.remove(key);
    });
  }

  Future<SsnetQuarter?> _quarter(
    DateTime start, {
    required bool refresh,
  }) async {
    if (_loadedQuarters[start] case final existing? when !refresh) {
      return existing;
    }
    final quarter = await _source.quarter(start);
    if (quarter != null) _loadedQuarters[start] = quarter;
    return quarter;
  }

  Future<DateTime?> nextPublishedQuarter(DateTime date) async {
    final target = lessonDate(date);
    final calendar = _calendarQuarter(target);
    var start = calendar;
    for (final quarter in _loadedQuarters.values) {
      if (quarter.weeks.any(
        (week) =>
            !target.isBefore(week.start) &&
            target.difference(week.start).inDays < 7,
      )) {
        start = quarter.calendarStart;
        break;
      }
    }
    final next = DateTime.utc(start.year, start.month + 3);
    if (_loadedQuarters[next] case final existing?) {
      return existing.weeks.first.start;
    }
    final now = DateTime.now();
    final last = _nextProbes[next];
    if (last != null && now.difference(last) < const Duration(minutes: 10)) {
      return null;
    }
    try {
      return (await _quarter(next, refresh: false))?.weeks.first.start;
    } on Exception {
      return null;
    } finally {
      _nextProbes[next] = DateTime.now();
    }
  }

  Future<void> preloadQuarter() async {
    await Future.wait<void>([
      ?_nextPrefetch,
      ..._warming.values,
      ..._warmingReadings.values,
    ]);
  }

  /// After the user has opted in, saves the following study quarter once SSNet
  /// publishes it. Runs only while the app is running (launch, resume, the
  /// 10-minute timer); a closed app makes no checks. Probes are persisted and
  /// spaced by [nextProbeInterval]; a fully saved quarter is never refetched.
  Future<void> prefetchNextQuarter(DateTime date, {DateTime? now}) async {
    final target = lessonDate(date);
    var start = _calendarQuarter(target);
    for (final quarter in _loadedQuarters.values) {
      if (quarter.weeks.any((week) => _inWeek(target, week))) {
        start = quarter.calendarStart;
        break;
      }
    }
    final next = DateTime.utc(start.year, start.month + 3);
    final key = _dateKey(next);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_nextCachedKey) == key) return;
    final clock = now ?? DateTime.now();
    final last = (prefs.getString(_nextProbeKey) ?? '').split('|');
    final probed = last.length == 2 && last.first == key
        ? int.tryParse(last.last)
        : null;
    if (_loadedQuarters[next] == null &&
        probed != null &&
        clock.millisecondsSinceEpoch - probed <
            nextProbeInterval.inMilliseconds) {
      return;
    }
    await prefs.setString(
      _nextProbeKey,
      '$key|${clock.millisecondsSinceEpoch}',
    );
    try {
      final quarter = await _quarter(next, refresh: false);
      if (quarter == null || quarter.weeks.isEmpty) return; // Not published.
      if (await _warmQuarter(quarter, skip: null, refresh: false)) {
        await prefs.setString(_nextCachedKey, key);
      }
    } on Exception {
      // Temporary source failure: the next allowed probe retries.
    }
  }

  Future<bool> _warmQuarter(
    SsnetQuarter quarter, {
    required SsnetWeek? skip,
    required bool refresh,
  }) async {
    if (_warming[quarter.calendarStart] case final pending?) {
      return pending;
    }
    final from = skip?.start ?? quarter.weeks.first.start;
    final queue = quarter.weeks.where((week) => week != skip).toList()
      ..sort(
        (a, b) => a.start
            .difference(from)
            .inDays
            .abs()
            .compareTo(b.start.difference(from).inDays.abs()),
      );
    var complete = true;
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final week = queue.removeAt(0);
        try {
          if (!refresh && await _weekSaved(week)) continue;
          await _downloadWeek(week);
        } on Exception {
          complete = false;
        }
      }
    }

    final job = Future.wait([
      worker(),
      worker(),
      worker(),
    ]).then((_) => complete);
    _warming[quarter.calendarStart] = job;
    try {
      return await job;
    } finally {
      _warming.remove(quarter.calendarStart);
    }
  }

  Future<bool> _weekSaved(SsnetWeek week) async {
    for (var offset = 0; offset < 7; offset++) {
      final date = week.start.add(Duration(days: offset));
      if ((await saved(date))?.references.isNotEmpty != true) return false;
    }
    return true;
  }

  Future<List<AdultLessonDay>> _downloadWeek(SsnetWeek week) async {
    final days = [
      for (final day in await _source.readWeek(week))
        AdultLessonDay(
          date: day.date,
          references: day.references,
          usesWeeklyReadings: day.weekly,
          weeklyTitle: week.title,
        ),
    ];
    final prefs = await SharedPreferences.getInstance();
    for (final day in days) {
      if (!await prefs.setString(
        '$_prefix${_dateKey(day.date)}',
        jsonEncode(day.toJson()),
      )) {
        throw const FormatException('Could not save SSNet readings');
      }
    }
    return days;
  }
}
