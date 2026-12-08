import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/promises_audio.dart';

void main() {
  test('export current promise parser audit', () {
    final rows =
        jsonDecode(File('assets/promises/promises.json').readAsStringSync())
            as List;
    final output = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        final entry = PromiseEntry.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        final refs = parsePromiseReference(entry.playbackReference);
        output.add({
          'id': row['promise_number'],
          'reference': row['reference'],
          'verses': [
            for (final r in refs)
              {'book': r.book, 'chapter': r.chapter, 'verse': r.verse},
          ],
        });
      } on FormatException {
        output.add({
          'id': row['promise_number'],
          'reference': row['reference'],
          'unresolved': true,
        });
      }
    }
    File(
      '/tmp/studybible-promises-audio-review/parsed-references.json',
    ).writeAsStringSync(jsonEncode(output));
    expect(output.length, 363);
    expect(output.where((r) => r['unresolved'] == true), isEmpty);
  });
}
