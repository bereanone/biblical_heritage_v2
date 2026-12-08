import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import '../../../core/bootstrap/publisher_content.dart';

/// Timing supplements attach only to the exact recording and source cues.
/// They never change audio, narration speed, saved positions, or user settings.
class RecordedWordTimings {
  RecordedWordTimings(this.assets);
  final AssetBundle assets;
  static final bundled = RecordedWordTimings(PublisherContent.instance);
  Future<Map<String, dynamic>>? _index;
  final _digests = <String, Future<String>>{};

  Future<Map<String, dynamic>> _loadIndex() async {
    try {
      final value =
          jsonDecode(
                await assets.loadString(
                  'assets/bundled_library/word_timings.json',
                ),
              )
              as Map<String, dynamic>;
      return value['schema'] == 1 ? value : const {};
    } catch (_) {
      return const {};
    }
  }

  static String fingerprint(Map<String, dynamic> track) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            track['chapter'],
            track['title'],
            track['file'],
            for (final c in track['cues'] as List? ?? const [])
              [c['start_ms'], c['end_ms'], c['text']],
          ]),
        ),
      )
      .toString();

  Future<Map<String, dynamic>> apply(
    Map<String, dynamic> track,
    File recording,
  ) async {
    try {
      final index = await (_index ??= _loadIndex());
      final identity = fingerprint(track);
      final entries = (index['fingerprints'] as Map?)?[identity] as List?;
      if (entries == null) return track;
      for (final raw in entries) {
        final entry = raw as Map;
        final hash = entry['audio_sha256'];
        if (hash is! String ||
            (track['sha256'] != null && track['sha256'] != hash)) {
          continue;
        }
        if (entry['cue_fingerprint'] != identity) continue;
        final asset = entry['asset'] as String;
        if (!RegExp(
          r'^assets/bundled_library/word_timings/[a-f0-9]{64}\.json$',
        ).hasMatch(asset)) {
          continue;
        }
        final data = await assets.load(asset);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (bytes.length != entry['bytes'] ||
            sha256.convert(bytes).toString() != entry['sha256']) {
          continue;
        }
        final supplement = jsonDecode(utf8.decode(bytes)) as Map;
        if (supplement['schema'] != 1 ||
            supplement['audio_sha256'] != hash ||
            supplement['cue_fingerprint'] != identity) {
          continue;
        }
        final stat = await recording.stat();
        if (stat.size != supplement['audio_bytes']) continue;
        final key =
            '${recording.path}:${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
        final actual = await _digests.putIfAbsent(
          key,
          () async =>
              (await sha256.bind(recording.openRead()).first).toString(),
        );
        if (actual != hash) continue;
        return applyVerified(track, supplement);
      }
    } catch (_) {
      // Missing/interrupted supplements must never disable a working recording.
    }
    return track;
  }

  /// Validate the complete supplement before exposing any changed cue.
  static Map<String, dynamic> applyVerified(
    Map<String, dynamic> track,
    Map supplement,
  ) {
    final original = track['cues'] as List;
    final cues = [
      for (final c in original) Map<String, dynamic>.from(c as Map),
    ];
    final seen = <int>{};
    final duration = supplement['duration_ms'] as int;
    for (final raw in supplement['cues'] as List) {
      final row = raw as Map;
      final i = row['cue'] as int;
      if (i < 0 || i >= cues.length || !seen.add(i)) {
        throw const FormatException('Invalid timed cue');
      }
      final cue = cues[i];
      final text = cue['text'] as String;
      if (sha256.convert(utf8.encode(text)).toString() != row['text_sha256'] ||
          cue['start_ms'] != row['original_start_ms']) {
        throw const FormatException('Timing source changed');
      }
      final start = row['start_ms'] as int;
      final end =
          (cue['end_ms'] as num?)?.round() ??
          (i + 1 < original.length
              ? (original[i + 1]['start_ms'] as num).round()
              : duration);
      if (start < 0 || start >= end || end > duration + 250) {
        throw const FormatException('Invalid timed interval');
      }
      final phrases = <Map<String, dynamic>>[];
      var previousOffset = -1;
      var previousTime = -1;
      for (final rawPhrase in row['phrases'] as List) {
        final p = Map<String, dynamic>.from(rawPhrase as Map);
        final a = p['source_start_offset'] as int;
        final z = p['source_end_offset'] as int;
        final time = p['start_ms'] as int;
        final finish = p['end_ms'] as int;
        if (a <= previousOffset ||
            a < 0 ||
            a >= z ||
            z > text.length ||
            text.substring(a, z) != p['text'] ||
            time < previousTime ||
            time < 0 ||
            finish < time ||
            finish > end - start + 1) {
          throw const FormatException('Invalid word anchor');
        }
        previousOffset = a;
        previousTime = time;
        phrases.add(p);
      }
      final oldCount = (cue['phrases'] as List? ?? const [])
          .where((p) => p['source_start_offset'] != null)
          .length;
      if (phrases.length > oldCount) {
        cue['start_ms'] = start;
        cue['phrases'] = phrases;
      }
    }
    for (var i = 1; i < cues.length; i++) {
      if ((cues[i]['start_ms'] as num) < (cues[i - 1]['start_ms'] as num)) {
        throw const FormatException('Timed cues out of order');
      }
    }
    return {...track, 'cues': cues};
  }
}
