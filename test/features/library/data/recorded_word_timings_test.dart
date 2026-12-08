import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/recorded_word_timings.dart';
import 'package:studybible2/features/library/presentation/recorded_library_audio_controls.dart';

class MemoryAssets extends CachingAssetBundle {
  MemoryAssets(this.values);
  final Map<String, List<int>> values;
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(values[key]!));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'installed timing is automatic and backs up only to the nearest reliable earlier word',
    () async {
      final root = await Directory.systemTemp.createTemp('timed-book-');
      addTearDown(() => root.delete(recursive: true));
      final file = await File('${root.path}/audio.mp3').writeAsBytes([1, 2, 3]);
      final hash = sha256.convert([1, 2, 3]).toString();
      const text =
          'First word, then an untimed stretch, and a close selected word.';
      final offset = text.indexOf('close');
      final track = <String, dynamic>{
        'chapter': 1,
        'title': 'Book',
        'file': 'audio.mp3',
        'sha256': hash,
        'cues': [
          {'text': text, 'start_ms': 1000, 'end_ms': 9000},
        ],
      };
      final id = RecordedWordTimings.fingerprint(track);
      Map<String, dynamic> anchor(String word, int start, int time) => {
        'text': word,
        'source_start_offset': start,
        'source_end_offset': start + word.length,
        'start_ms': time,
        'end_ms': time + 200,
      };
      final overlay = {
        'schema': 1,
        'audio_sha256': hash,
        'audio_bytes': 3,
        'cue_fingerprint': id,
        'duration_ms': 10000,
        'cues': [
          {
            'cue': 0,
            'text_sha256': sha256.convert(utf8.encode(text)).toString(),
            'original_start_ms': 1000,
            'start_ms': 1000,
            'phrases': [anchor('First', 0, 0), anchor('close', offset, 6500)],
          },
        ],
      };
      final bytes = utf8.encode(jsonEncode(overlay));
      final digest = sha256.convert(bytes).toString();
      final asset = 'assets/bundled_library/word_timings/$digest.json';
      final index = {
        'schema': 1,
        'fingerprints': {
          id: [
            {
              'audio_sha256': hash,
              'cue_fingerprint': id,
              'asset': asset,
              'sha256': digest,
              'bytes': bytes.length,
            },
          ],
        },
      };
      final timings = RecordedWordTimings(
        MemoryAssets({
          asset: bytes,
          'assets/bundled_library/word_timings.json': utf8.encode(
            jsonEncode(index),
          ),
        }),
      );
      final result = await timings.apply(track, file);
      expect(result['cues'][0]['phrases'], hasLength(2));
      final cue = RecordedLibraryAudioCue(
        const Duration(seconds: 1),
        text,
        phrases: [
          RecordedLibraryAudioCue(
            const Duration(milliseconds: 6500),
            'close',
            sourceOffset: offset,
            sourceEndOffset: offset + 5,
          ),
        ],
      );
      expect(
        recordedWordSeekPosition(cue, text.indexOf('selected')),
        const Duration(milliseconds: 7420),
      );
      expect(result['cues'][0]['text'], text);
      expect(await file.readAsBytes(), [1, 2, 3]);
      await file.writeAsBytes([1, 2, 4]);
      expect(identical(await timings.apply(track, file), track), isTrue);
      final otherEdition = {
        ...track,
        'cues': [
          {'text': 'Other edition', 'start_ms': 1000, 'end_ms': 9000},
        ],
      };
      expect(
        identical(await timings.apply(otherEdition, file), otherEdition),
        isTrue,
      );
    },
  );
  test('a damaged word offset cannot partially replace working timings', () {
    final track = <String, dynamic>{
      'cues': [
        {'text': 'word', 'start_ms': 0, 'end_ms': 1000},
      ],
    };
    final supplement = {
      'duration_ms': 1000,
      'cues': [
        {
          'cue': 0,
          'text_sha256': sha256.convert(utf8.encode('word')).toString(),
          'original_start_ms': 0,
          'start_ms': 0,
          'phrases': [
            {
              'text': 'word',
              'source_start_offset': 2,
              'source_end_offset': 6,
              'start_ms': 100,
              'end_ms': 300,
            },
          ],
        },
      ],
    };
    expect(
      () => RecordedWordTimings.applyVerified(track, supplement),
      throwsFormatException,
    );
    expect(track['cues'][0].containsKey('phrases'), isFalse);
  });
}
