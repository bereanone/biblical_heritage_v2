// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';
import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/theme/app_settings_service.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/library/presentation/library_speech_queue.dart';
import 'package:studybible2/features/library/presentation/recorded_library_audio_controls.dart';
import '../../../support/fake_audioplayers_platform.dart';
import 'recorded_heading_playback_test.dart' as support;

class RatePlayer extends support.TrackingPlayer {
  final rates = <double>[];
  @override
  Future<void> setPlaybackRate(String playerId, double playbackRate) async {
    rates.add(playbackRate);
  }
}

void main() {
  test('a recorded opening title is reused only at the chapter start', () {
    final file = File('unused.mp3');
    const title = 'The Love of God';
    final opening = RecordedLibraryAudioTrack(
      1,
      title,
      file,
      cues: const [
        RecordedLibraryAudioCue(Duration.zero, 'Chapter 1 — The Love of God.'),
      ],
    );
    final laterHeading = RecordedLibraryAudioTrack(
      1,
      title,
      file,
      cues: const [RecordedLibraryAudioCue(Duration(seconds: 30), title)],
    );
    expect(opening.opensWithChapterTitle, isTrue);
    expect(laterHeading.opensWithChapterTitle, isFalse);
  });

  testWidgets(
    'speed and title announcements work without moving the current position',
    (tester) async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      installFakeAudioplayers();
      final player = RatePlayer();
      AudioplayersPlatformInterface.instance = player;
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('reading-speed-'),
      ))!;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      await tester.runAsync(() async {
        await UserDatabase.instance.close();
        await AppSettingsService.instance.loadRawSetting('speed_setup');
      });
      final announcements = <(String, double)>[];
      Completer<void>? pendingTitle;
      var editingPronunciations = false;
      final package = RecordedLibraryAudioPackage('Lessons on Faith', [
        RecordedLibraryAudioTrack(
          2,
          'Lessons on Faith',
          File('${dir.path}/track.mp3'),
          cues: [
            const RecordedLibraryAudioCue(
              Duration.zero,
              'Opening words.',
              sourceCursor: '0',
            ),
            const RecordedLibraryAudioCue(
              Duration(seconds: 4),
              'A complete paragraph.',
              sourceCursor: '1',
            ),
          ],
        ),
      ]);
      final sepia = buildAppTheme(AppThemeMode.sepia);
      final width = switch (defaultTargetPlatform) {
        TargetPlatform.macOS => 900.0,
        TargetPlatform.iOS => 768.0,
        _ => 320.0,
      };
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: sepia,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: RecordedLibraryAudioControls(
                  package: package,
                  bookId: 'speed-test',
                  beforePlay: () async {},
                  announceChapterTitle: (title, speed) {
                    announcements.add((title, speed));
                    return (pendingTitle = Completer<void>()).future;
                  },
                  cancelChapterAnnouncement: () async =>
                      pendingTitle?.complete(),
                  editPronunciations: () async => editingPronunciations = true,
                  startCursor: '1',
                  selectedCursor: () => '1',
                  load: (cursor) async => switch (cursor) {
                    '0' => const LibrarySpeechItem(
                      cursor: '0',
                      nextCursor: '1',
                      text: 'Opening words.',
                    ),
                    '1' => const LibrarySpeechItem(
                      cursor: '1',
                      nextCursor: '2',
                      text: 'A complete paragraph.',
                    ),
                    _ => null,
                  },
                  reveal: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      for (var i = 0; i < 100 && find.text('Play').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      final speed = find.byTooltip('Reading speed');
      expect(speed, findsOneWidget);
      expect(find.byTooltip('eLibrary audio settings'), findsNothing);
      expect(tester.getCenter(speed).dx, closeTo(width / 2, 1));
      if (width >= 768) {
        expect(
          tester.getCenter(speed).dy,
          closeTo(tester.getCenter(find.text('Play')).dy, 1),
        );
      }
      expect(tester.takeException(), isNull);

      Future<void> finishSheetAnimation() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      await tester.tap(speed);
      await finishSheetAnimation();
      expect(find.text('eLibrary Audio Settings'), findsOneWidget);
      final slider = find.byType(Slider);
      tester.widget<Slider>(slider).onChanged!(1.25);
      await tester.pump();
      await tester.tap(find.byTooltip('Close audio settings'));
      await finishSheetAnimation();
      expect(find.text('Speed 1.25×'), findsOneWidget);
      expect(player.rates.last, 1.25);
      expect(player.resumes, 0);

      await tester.tap(find.text('Play'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      expect(player.rates.last, 1.25);
      expect(player.resumes, 1);
      expect(player.seeks.last, const Duration(seconds: 4));

      await tester.tap(speed);
      await finishSheetAnimation();
      await tester.tap(find.text('1.0× (Normal)'));
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, 1.0);
      expect(player.rates.last, 1.0);
      tester.widget<Slider>(slider).onChanged!(1.1);
      await tester.pump();
      expect(player.rates.last, 1.1);
      expect(
        player.resumes,
        1,
        reason: 'Changing speed keeps the recording playing',
      );
      await tester.tap(find.text('Pronunciations'));
      await finishSheetAnimation();
      expect(editingPronunciations, isTrue);

      final loop = find.byKey(const ValueKey('elibrary-audio-loop'));
      Color? loopBackground() => tester
          .widget<IconButton>(
            find.descendant(of: loop, matching: find.byType(IconButton)),
          )
          .style
          ?.backgroundColor
          ?.resolve({});
      Color? loopForeground() => tester
          .widget<IconButton>(
            find.descendant(of: loop, matching: find.byType(IconButton)),
          )
          .style
          ?.foregroundColor
          ?.resolve({});
      expect(loopBackground(), sepia.colorScheme.surfaceContainerHighest);
      expect(loopForeground(), sepia.colorScheme.onSurface);
      await tester.tap(loop);
      await tester.pump();
      expect(find.text('Looping chapter 2'), findsOneWidget);
      expect(loopBackground(), sepia.colorScheme.primaryContainer);
      expect(loopForeground(), sepia.colorScheme.onPrimaryContainer);
      expect(find.text('Loop chapter'), findsNothing);
      await tester.tap(loop);
      await tester.pump();
      expect(find.text('Looping chapter 2'), findsNothing);
      expect(find.text('Loop chapter'), findsNothing);

      await tester.longPress(loop);
      await finishSheetAnimation();
      expect(find.text('Loop chapter'), findsOneWidget);
      await tester.tap(find.text('Loop book'));
      await finishSheetAnimation();
      await tester.tap(loop);
      await tester.pump();
      expect(find.text('Looping Lessons on Faith'), findsNothing);
      await tester.tap(loop);
      await tester.pump();
      expect(find.text('Looping Lessons on Faith'), findsOneWidget);
      expect(find.text('Loop book'), findsNothing);

      await tester.longPress(loop);
      await finishSheetAnimation();
      await tester.tap(find.text('Loop chapter'));
      await finishSheetAnimation();
      expect(announcements, isEmpty, reason: 'The first play stays unchanged');

      player.events.add(const AudioEvent(eventType: AudioEventType.complete));
      await tester.pump();
      expect(announcements, [('Lessons on Faith', 1.1)]);
      expect(player.resumes, 1, reason: 'Wait for the title to finish');
      pendingTitle!.complete();
      await tester.pump();
      expect(player.resumes, 2);
      expect(player.seeks.last, Duration.zero);
      expect(player.rates.last, 1.1);

      player.events.add(const AudioEvent(eventType: AudioEventType.complete));
      await tester.pump();
      expect(announcements, hasLength(2));
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(pendingTitle!.isCompleted, isTrue);
      expect(player.resumes, 2, reason: 'Pause stops the pending restart');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await UserDatabase.instance.close();
        await dir.delete(recursive: true);
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );
}
