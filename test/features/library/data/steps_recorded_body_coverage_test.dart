import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'shipped SC recording covers every author paragraph including standalone references',
    () {
      final fixture =
          jsonDecode(
                File(
                  'test/fixtures/sc_author_body_coverage.json',
                ).readAsStringSync(),
              )
              as Map;
      final specs =
          jsonDecode(
                File('assets/bundled_library/audio.json').readAsStringSync(),
              )
              as Map;
      final spec =
          (specs['packages'] as List).singleWhere((p) => p['id'] == 'sc')
              as Map;
      final file =
          (spec['files'] as List).singleWhere(
                (f) => f['name'] == 'audio-manifest.json',
              )
              as Map;
      final manifest =
          jsonDecode(File(file['asset'] as String).readAsStringSync()) as Map;
      const egwVoiceReference =
          'cadac71920a79269533ee75db3d4b5ac54d8137a24f199d0c40832a1c381967f';
      expect(manifest['voice'], 'SC3');
      expect(manifest['reference_sha256'], egwVoiceReference);
      final cues = <String, Map>{};
      for (final track in manifest['tracks'] as List) {
        for (final raw in track['cues'] as List) {
          final cue = raw as Map;
          final ref = cue['source_refcode'] as String;
          expect(
            cues.containsKey(ref),
            isFalse,
            reason: 'Duplicate recording for $ref',
          );
          for (final segment in cue['voice_segments'] as List) {
            expect(segment['voice'], 'SC3', reason: ref);
            expect(segment['reference_sha256'], egwVoiceReference, reason: ref);
          }
          cues[ref] = cue;
        }
      }
      String words(String s) => s
          .toLowerCase()
          .replaceAll('’', "'")
          .replaceAll(RegExp(r'\[\d+\]'), '')
          .replaceAll(RegExp(r"[^a-z0-9']+"), ' ')
          .trim();
      expect(cues.length, 276);
      for (final row in fixture['body_paragraphs'] as List) {
        final cue = cues[row['reference']];
        expect(cue, isNotNull, reason: 'Omitted ${row['reference']}');
        expect(
          sha256.convert(utf8.encode(words(cue!['text'] as String))).toString(),
          row['words_sha256'],
          reason: row['reference'],
        );
      }
      expect(
        cues['SC 25.4']!['spoken_text'],
        'Psalms chapter fifty-one, verses one through fourteen.',
      );
    },
  );
}
