import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import 'package:studybible2/core/theme/app_settings_service.dart';

class PromiseEntry {
  const PromiseEntry({
    required this.number,
    required this.topic,
    required this.text,
    required this.reference,
    this.lookupReference,
    this.question = '',
    this.claim = '',
    this.prayer = '',
  });

  final int number;
  final String topic;
  final String text;
  final String reference;
  final String? lookupReference;
  final String question;
  final String claim;
  final String prayer;
  String get playbackReference => lookupReference ?? reference;

  factory PromiseEntry.fromJson(Map<String, dynamic> row) => PromiseEntry(
    number: row['promise_number'] as int,
    topic: row['category'] as String,
    text: row['promise_text'] as String,
    reference: row['reference'] as String,
    lookupReference:
        row['lookup_reference'] as String? ?? _originalLookupReference(row),
    question: row['problem'] as String? ?? '',
    claim: row['how_to_claim'] as String? ?? '',
    prayer: row['prayer'] as String? ?? '',
  );
}

// Preserve the original printed citation while resolving its known punctuation
// shorthand against the exact original entry and the bundled Bible text.
String? _originalLookupReference(Map<String, dynamic> row) {
  if (row['promise_number'] == 11 &&
      row['reference'] == 'Titus 1, 2' &&
      row['promise_text'] ==
          "'In hope of eternal life, which God, that cannot lie, promised before the world began'") {
    return 'Titus 1:2';
  }
  if (row['promise_number'] == 125 &&
      row['reference'] == 'Jude 24' &&
      row['promise_text'] ==
          "'Now unto him that is able to keep you from falling.'") {
    return 'Jude 1:24';
  }
  return null;
}

/// A separate settings key keeps the standalone app and its database intact.
class PromisesRepository {
  PromisesRepository({
    Future<String> Function()? loadContent,
    Future<String?> Function(String)? loadSetting,
    Future<void> Function(String, String)? saveSetting,
  }) : _loadContent =
           loadContent ??
           (() => rootBundle.loadString('assets/promises/promises.json')),
       _loadSetting = loadSetting ?? AppSettingsService.instance.loadRawSetting,
       _saveSetting = saveSetting ?? AppSettingsService.instance.saveRawSetting;

  static const savedKey = 'promises.saved.v1';
  final Future<String> Function() _loadContent;
  final Future<String?> Function(String) _loadSetting;
  final Future<void> Function(String, String) _saveSetting;

  Future<List<PromiseEntry>> loadAll() async {
    final rows = [
      ...jsonDecode(await _loadContent()) as List,
      ...await _personalRows().then(
        (rows) => rows.where((row) => row['removed'] != true).toList(),
      ),
    ];
    return rows
        .map(
          (row) => PromiseEntry.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  Future<Set<int>> loadSaved() async {
    final raw = await _loadSetting(savedKey);
    if (raw == null) return {};
    return (jsonDecode(raw) as List).cast<int>().toSet();
  }

  Future<void> save(Set<int> ids) =>
      _saveSetting(savedKey, jsonEncode(ids.toList()..sort()));

  static const titleKey = 'promises.collectionTitle.v1';
  Future<String> loadTitle() async =>
      (await _loadSetting(titleKey)) ?? 'My promises';
  Future<void> saveTitle(String title) async {
    final value = title.trim();
    if (value.isEmpty || value.length > 60) {
      throw const FormatException('Enter a name up to 60 characters.');
    }
    await _saveSetting(titleKey, value);
  }

  static const personalKey = 'promises.personal.v1';

  Future<List<dynamic>> _personalRows() async {
    final raw = await _loadSetting(personalKey);
    return raw == null ? [] : jsonDecode(raw) as List;
  }

  Future<PromiseEntry> addPersonal({
    required String text,
    required String reference,
    required String lookupReference,
    required String category,
  }) async {
    final topic = category.trim();
    if (topic.isEmpty || text.trim().isEmpty) {
      throw const FormatException('Choose a category before saving.');
    }
    final rows = await _personalRows();
    final matches = rows.where(
      (r) =>
          r['promise_text'] == text &&
          r['reference'] == reference &&
          r['category'] == topic,
    );
    Map<String, dynamic> row;
    if (matches.isNotEmpty) {
      row = Map<String, dynamic>.from(matches.first as Map);
    } else {
      final minimum = rows.fold<int>(
        0,
        (value, r) => min(value, r['promise_number'] as int),
      );
      row = {
        'promise_number': minimum - 1,
        'category': topic,
        'promise_text': text,
        'reference': reference,
        'lookup_reference': lookupReference,
      };
      rows.add(row);
      await _saveSetting(personalKey, jsonEncode(rows));
    }
    row.remove('removed');
    final index = rows.indexWhere(
      (r) => r['promise_number'] == row['promise_number'],
    );
    rows[index] = row;
    await _saveSetting(personalKey, jsonEncode(rows));
    final saved = await loadSaved();
    await save({...saved, row['promise_number'] as int});
    return PromiseEntry.fromJson(row);
  }

  Future<void> setPersonalRemoved(int number, bool removed) async {
    final rows = await _personalRows();
    final row = rows.firstWhere((r) => r['promise_number'] == number);
    row['removed'] = removed;
    await _saveSetting(personalKey, jsonEncode(rows));
  }

  Future<List<PromiseEntry>> loadRemoved() async => (await _personalRows())
      .where((r) => r['removed'] == true)
      .map((r) => PromiseEntry.fromJson(Map<String, dynamic>.from(r as Map)))
      .toList();

  Future<void> changePersonalCategory(int number, String category) async {
    if (category.trim().isEmpty) {
      throw const FormatException('Choose a category.');
    }
    final rows = await _personalRows();
    final row = rows.firstWhere((r) => r['promise_number'] == number);
    row['category'] = category.trim();
    await _saveSetting(personalKey, jsonEncode(rows));
  }

  static const currentKey = 'promises.current.v1';

  /// Reopening a devotional is not a new draw from the shuffled collection.
  Future<({PromiseEntry entry, String? topic})?> loadCurrent(
    List<PromiseEntry> entries,
  ) async {
    final raw = await _loadSetting(currentKey);
    if (raw == null) return null;
    final state = jsonDecode(raw) as Map;
    final matches = entries.where((entry) => entry.number == state['number']);
    if (matches.isEmpty) return null;
    final entry = matches.first;
    final topic = state['topic'] as String?;
    return (entry: entry, topic: topic == entry.topic ? topic : null);
  }

  Future<void> saveCurrent(PromiseEntry entry, {String? topic}) => _saveSetting(
    currentKey,
    jsonEncode({'number': entry.number, 'topic': topic}),
  );

  static const shuffleKey = 'promises.shuffle.v1';

  /// Draw without replacement, retaining a separate cycle for each topic.
  /// Save before returning so an interrupted save never silently loses history.
  Future<PromiseEntry> next(
    List<PromiseEntry> entries, {
    String? topic,
    int? current,
    Random? random,
  }) async {
    if (entries.isEmpty) throw StateError('No promises in this topic.');
    final raw = await _loadSetting(shuffleKey);
    final history = raw == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final key = topic == null ? 'all' : 'topic:$topic';
    final state = Map<String, dynamic>.from(history[key] as Map? ?? {});
    final valid = entries.map((e) => e.number).toSet();
    final seen = (state['seen'] as List? ?? []).cast<int>().toSet()
      ..retainAll(valid);
    var choices = entries.where((e) => !seen.contains(e.number)).toList();
    if (choices.isEmpty) {
      seen.clear();
      choices = entries.toList();
    }
    final last = current ?? state['last'] as int?;
    if (choices.length > 1) choices.removeWhere((e) => e.number == last);
    final selected = choices[(random ?? Random()).nextInt(choices.length)];
    seen.add(selected.number);
    history[key] = {'seen': seen.toList()..sort(), 'last': selected.number};
    await _saveSetting(shuffleKey, jsonEncode(history));
    return selected;
  }
}

PromiseEntry anotherPromise(
  List<PromiseEntry> entries,
  int? current,
  Random random,
) {
  final choices = entries.where((entry) => entry.number != current).toList();
  if (choices.isEmpty) return entries.first;
  return choices[random.nextInt(choices.length)];
}
