import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/promises_audio.dart';
import 'package:studybible2/features/promises/presentation/promises_dialog.dart';
import 'package:studybible2/features/reader/presentation/bundled_bible_audio_narrator.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_qwen_audio_cache.dart';

void main() {
  test(
    'approved Hosea Promise uses only the accepted recording and exact source',
    () {
      final catalog =
          jsonDecode(
                File('assets/audio/qwen_bible/catalog.json').readAsStringSync(),
              )
              as Map<String, dynamic>;
      final source =
          (catalog['chapters'] as List).firstWhere(
                (row) => row['book'] == 28 && row['chapter'] == 14,
              )
              as Map<String, dynamic>;
      final chapter = BundledChapter.fromJson(source);
      final approved = tagApprovedPromiseRecording(chapter, 4)!;
      expect(
        sha256.convert(File(approved.asset).readAsBytesSync()).toString(),
        approved.sha256,
      );
      expect(tagApprovedPromiseRecording(chapter, 3), isNull);
      final unknown = BundledChapter.fromJson({
        ...source,
        'audioSha256': 'other',
      });
      expect(tagApprovedPromiseRecording(unknown, 4), isNull);
    },
  );

  test(
    'all 363 original entries resolve to reviewed exact-source verse ranges and complete reference cues',
    () {
      final rows =
          jsonDecode(File('assets/promises/promises.json').readAsStringSync())
              as List;
      final source =
          jsonDecode(
                File('assets/promises/verse_ranges.json').readAsStringSync(),
              )
              as Map;
      final ranges = source['ranges'] as Map;
      final books = source['bookNumbers'] as Map;
      final chapters =
          (jsonDecode(
                    File(
                      'assets/audio/qwen_bible/catalog.json',
                    ).readAsStringSync(),
                  )
                  as Map)['chapters']
              as List;
      final cues =
          (jsonDecode(
                    File(
                      'assets/audio/qwen_loop_cues/manifest.json',
                    ).readAsStringSync(),
                  )
                  as Map)['cues']
              as List;
      final names = cues.map((c) => c['name']).toSet();
      final covered = <String>{};
      final verified = <String>{};
      for (final row in rows) {
        final entry = PromiseEntry.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        for (final ref in parsePromiseReference(entry.playbackReference)) {
          final book = books[ref.book] as int;
          final key = '$book:${ref.chapter}:${ref.verse}';
          final range = Map<String, dynamic>.from(ranges[key] as Map);
          final chapter = BundledChapter.fromJson(
            Map<String, dynamic>.from(
              chapters.firstWhere(
                    (c) => c['book'] == book && c['chapter'] == ref.chapter,
                  )
                  as Map,
            ),
          );
          expect(range['sha256'], chapter.audioSha256);
          if (verified.add(chapter.asset)) {
            expect(
              sha256.convert(File(chapter.asset).readAsBytesSync()).toString(),
              chapter.audioSha256,
            );
          }
          expect(range['start'], greaterThanOrEqualTo(0));
          expect(range['end'], greaterThan(range['start']));
          expect(
            range['end'],
            lessThanOrEqualTo(chapter.durationSeconds + .001),
          );
          expect(
            tagPromiseVerseRange(
              chapter: chapter,
              verse: ref.verse,
              referenceAfterVerse: true,
              reviewed: range,
            ),
            (range['start'], range['end']),
          );
          expect(
            tagPromiseVerseRange(
              chapter: chapter,
              verse: ref.verse,
              referenceAfterVerse: false,
              reviewed: range,
            ),
            chapter.rangeForVerse(ref.verse),
          );
          expect(
            tagPromiseVerseRange(
              chapter: chapter,
              verse: ref.verse,
              referenceAfterVerse: true,
              reviewed: {...range, 'sha256': 'unknown'},
            ),
            chapter.rangeForVerse(ref.verse),
          );
          expect(names, contains('book_${book.toString().padLeft(2, '0')}'));
          expect(
            names,
            contains('chapter_${ref.chapter.toString().padLeft(3, '0')}'),
          );
          expect(
            names,
            contains('verse_${ref.verse.toString().padLeft(3, '0')}'),
          );
          covered.add(key);
        }
      }
      expect(rows.length, 363);
      expect(covered.length, 370);
      expect(covered, ranges.keys.toSet());
    },
  );

  test(
    'half-second lead-in is silent and precedes both verse and reference',
    () {
      final wav = File('assets/promises/lead_in.wav').readAsBytesSync();
      final header = ByteData.sublistView(wav);
      expect(header.getUint32(24, Endian.little), 24000);
      expect(wav.length - 44, 12000 * 2);
      expect(wav.skip(44).every((b) => b == 0), isTrue);
      expect(
        sha256.convert(wav).toString(),
        '6043c420a1d463d946725d1942bf8b2233f172de243ec85f2ae8f9431acdb755',
      );
      final order = tagRecordedSegments(
        verse: {'path': 'verse'},
        reference: [
          {'path': 'book'},
          {'path': 'chapter'},
          {'path': 'number'},
        ],
        referenceAfterVerse: true,
        leadIn: {'path': 'silence'},
      );
      expect(order.map((r) => r['path']), [
        'silence',
        'verse',
        'silence',
        'book',
        'chapter',
        'number',
      ]);
    },
  );

  test(
    'Matthew 28:18 excludes the following Go without altering chapter timing',
    () {
      final rows =
          (jsonDecode(
                    File(
                      'assets/audio/qwen_bible/catalog.json',
                    ).readAsStringSync(),
                  )
                  as Map)['chapters']
              as List;
      final row = Map<String, dynamic>.from(
        rows.firstWhere((r) => r['book'] == 40 && r['chapter'] == 28) as Map,
      );
      final chapter = BundledChapter.fromJson(row);
      expect(
        sha256.convert(File(chapter.asset).readAsBytesSync()).toString(),
        chapter.audioSha256,
      );
      expect(chapter.rangeForVerse(18), (111.127, 116.508));
      final unknown = BundledChapter.fromJson({
        ...row,
        'audioSha256': 'unknown',
      });
      expect(unknown.rangeForVerse(18), (
        chapter.secondsForVerse(18),
        chapter.secondsForVerse(19),
      ));
      expect(chapter.rangeForVerse(19), unknown.rangeForVerse(19));
    },
  );
  final catalog =
      (jsonDecode(
                File('assets/audio/qwen_bible/catalog.json').readAsStringSync(),
              )
              as Map)['chapters']
          as List;
  for (final testCase in [(22, 26, 146.43, 153.425), (34, 4, 21.406, 25.901)]) {
    test(
      'Psalm ${testCase.$1}:${testCase.$2} fixes isolated extraction for exact original recording only',
      () {
        final row = Map<String, dynamic>.from(
          catalog.firstWhere(
                (r) => r['book'] == 19 && r['chapter'] == testCase.$1,
              )
              as Map,
        );
        final chapter = BundledChapter.fromJson(row);
        expect(
          sha256.convert(File(chapter.asset).readAsBytesSync()).toString(),
          chapter.audioSha256,
        );
        expect(chapter.rangeForVerse(testCase.$2), (testCase.$3, testCase.$4));
        final unknown = BundledChapter.fromJson({
          ...row,
          'audioSha256': 'unrecognized recording',
        });
        expect(unknown.rangeForVerse(testCase.$2), (
          chapter.secondsForVerse(testCase.$2)!,
          chapter.secondsForVerse(testCase.$2 + 1)!,
        ));
        expect(
          chapter.secondsForVerse(testCase.$2),
          unknown.secondsForVerse(testCase.$2),
        );
        expect(
          chapter.rangeForVerse(testCase.$2 + 1),
          unknown.rangeForVerse(testCase.$2 + 1),
        );
      },
    );
  }
  test('Proverbs opening correction is limited to the verified recording', () {
    final row = Map<String, dynamic>.from(
      catalog.firstWhere((r) => r['book'] == 20 && r['chapter'] == 18) as Map,
    );
    final chapter = BundledChapter.fromJson(row);
    expect(
      sha256.convert(File(chapter.asset).readAsBytesSync()).toString(),
      chapter.audioSha256,
    );
    expect(chapter.rangeForVerse(24), (119.951, 125.44));
    final unknown = BundledChapter.fromJson({...row, 'audioSha256': 'unknown'});
    expect(unknown.rangeForVerse(24), (
      chapter.secondsForVerse(24),
      chapter.durationSeconds,
    ));
    expect(chapter.rangeForVerse(23), unknown.rangeForVerse(23));
  });
  test(
    'reference windows match every original recording and stay inside decoded frames',
    () {
      final windows =
          (jsonDecode(
                    File(
                      'assets/promises/reference_cue_windows.json',
                    ).readAsStringSync(),
                  )
                  as Map)['cues']
              as Map;
      final cues =
          (jsonDecode(
                    File(
                      'assets/audio/qwen_loop_cues/manifest.json',
                    ).readAsStringSync(),
                  )
                  as Map)['cues']
              as List;
      expect(windows.length, cues.length);
      for (final cue in cues) {
        final window = windows[cue['name']] as Map;
        expect(window['sha256'], cue['audio_sha256']);
        final bytes = File(
          "assets/audio/qwen_loop_cues/${cue['name']}.m4a",
        ).readAsBytesSync();
        expect(sha256.convert(bytes).toString(), window['sha256']);
        expect(window['startSeconds'], greaterThanOrEqualTo(0));
        expect(window['endSeconds'], greaterThan(window['startSeconds']));
        expect(
          window['endSeconds'],
          lessThanOrEqualTo((window['sourceFrames'] as int) / 24000),
        );
      }
    },
  );
  test(
    'promise reference survives playback resolution and reuses exact recorded verse',
    () {
      const text =
          'I sought the LORD, and he heard me, and delivered me from all my fears.';
      final clip = promiseSpeechClip(
        text: text,
        blockId: 1,
        bookName: 'Psalms',
        chapter: 34,
        verse: 4,
      ).resolved(speakReference: true)!;
      expect(clip.sourceReference, isNotNull);
      expect(
        tagCanUseQwen(
          clip,
          const BibleVerseRecord(
            blockId: 1,
            bookNumber: 19,
            bookName: 'Psalms',
            chapter: 34,
            verse: 4,
            text: text,
          ),
        ),
        isTrue,
      );
      final verse = <String, Object>{'path': 'verse'};
      final reference = <Map<String, Object>>[
        {'path': 'book'},
        {'path': 'chapter'},
        {'path': 'number'},
      ];
      expect(
        tagRecordedSegments(
          verse: verse,
          reference: reference,
          referenceAfterVerse: true,
        ).map((r) => r['path']),
        ['verse', 'book', 'chapter', 'number'],
      );
      expect(
        tagRecordedSegments(
          verse: verse,
          reference: reference,
        ).map((r) => r['path']),
        ['book', 'chapter', 'number', 'verse'],
      );
    },
  );
  test(
    'all original prayers, questions and guidance survive model loading verbatim',
    () async {
      final data = File('assets/promises/promises.json').readAsStringSync();
      final rows = jsonDecode(data) as List;
      final entries = await PromisesRepository(
        loadContent: () async => data,
        loadSetting: (_) async => null,
      ).loadAll();
      expect(entries.length, 363);
      for (var i = 0; i < rows.length; i++) {
        expect(entries[i].prayer, rows[i]['prayer']);
        expect(entries[i].question, rows[i]['problem']);
        expect(entries[i].claim, rows[i]['how_to_claim'] ?? '');
      }
    },
  );
  testWidgets(
    'Lord’s Day entry displays its original question and prayer together',
    (tester) async {
      final rows =
          jsonDecode(File('assets/promises/promises.json').readAsStringSync())
              as List;
      final row = rows.firstWhere((r) => r['promise_number'] == 333);
      final repo = PromisesRepository(
        loadContent: () async => jsonEncode([row]),
        loadSetting: (_) async => null,
        saveSetting: (_, _) async {},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PromisesDialog(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(row['problem'] as String), findsOneWidget);
      expect(find.text(row['prayer'] as String), findsOneWidget);
      await tester.ensureVisible(find.text('Suggested prayer'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
