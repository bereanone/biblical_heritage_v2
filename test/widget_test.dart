import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/app/study_bible_app.dart';
import 'package:studybible2/core/bootstrap/library_root_service.dart';
import 'package:studybible2/core/database/elibrary_database.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/core/theme/app_settings_service.dart';
import 'package:studybible2/core/theme/theme_preferences.dart';
import 'package:studybible2/features/library/presentation/mac_reader_autoscroll_controller.dart';
import 'package:studybible2/features/reader/presentation/bible_explorer_screen.dart';

import 'support/fake_audioplayers_platform.dart';

Future<void> _pumpUntilEntryScreen(WidgetTester tester) async {
  await _pumpUntilText(tester, 'Biblical Heritage #StudyBible');
}

Future<void> _pumpUntilText(WidgetTester tester, String text) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (find.text(text).evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  expect(find.text(text), findsOneWidget);
}

Future<void> _pumpUntilBibleExplorerReady(WidgetTester tester) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (find.byTooltip('History').evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  expect(find.byTooltip('History'), findsWidgets);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  installFakeAudioplayers();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('studybible/recorded_audio'),
        (call) async => null,
      );

  late Directory supportDir;
  late Directory documentsDir;
  late Directory libraryRootDir;

  setUp(() async {
    await UserDatabase.instance.close();
    await ELibraryDatabase.instance.close();
    supportDir = await Directory.systemTemp.createTemp('widget_support_');
    documentsDir = await Directory.systemTemp.createTemp('widget_docs_');
    libraryRootDir = await Directory.systemTemp.createTemp('widget_library_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return switch (call.method) {
            'getApplicationSupportDirectory' => supportDir.path,
            'getApplicationDocumentsDirectory' => documentsDir.path,
            'getTemporaryDirectory' => supportDir.path,
            'getLibraryDirectory' => supportDir.path,
            _ => supportDir.path,
          };
        });
    LibraryRootService.instance.invalidateCachedSelection();
    await LibraryRootService.instance.setLibraryRoot(path: libraryRootDir.path);
    final mode = await ThemePreferences.instance.loadThemeMode();
    await AppSettingsService.instance.applyThemePreset(mode);
    await AppSettingsService.instance.loadVisualSettings(mode);
  });

  tearDown(() async {
    LibraryRootService.instance.invalidateCachedSelection();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
  });

  testWidgets('shows the entry screen first', (tester) async {
    await tester.pumpWidget(const StudyBibleApp());
    await _pumpUntilEntryScreen(tester);

    expect(find.text('Biblical Heritage #StudyBible'), findsOneWidget);
    expect(find.text('Bible Explorer'), findsOneWidget);
  });

  testWidgets('can switch to night theme from the theme button', (
    tester,
  ) async {
    await tester.pumpWidget(const StudyBibleApp());
    await _pumpUntilEntryScreen(tester);

    await tester.tap(find.text('aA'));
    await tester.pumpAndSettle();

    expect(find.text('Night'), findsWidgets);

    await tester.tap(find.text('Night').last);
    await tester.pumpAndSettle();

    expect(find.text('Night'), findsNothing);
  });

  testWidgets('bible explorer button opens the new small explorer screen', (
    tester,
  ) async {
    await tester.pumpWidget(const StudyBibleApp());
    await _pumpUntilEntryScreen(tester);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -500),
    );
    await tester.pump();
    await tester.tap(find.text('Bible Explorer'));
    await _pumpUntilBibleExplorerReady(tester);

    expect(find.textContaining('Genesis'), findsWidgets);
    expect(find.byTooltip('History'), findsWidgets);
    expect(find.byTooltip('Commentary'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'Bible speed stays accessible and changes the saved and native rate',
    (tester) async {
      const audioChannel = MethodChannel('studybible/recorded_audio');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(audioChannel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'setAnnouncementEvents' => (call.arguments['events'] as List).length,
          'state' => {'position': 1.0, 'playing': true, 'duration': 100.0},
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(audioChannel, null));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 700);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final settings = AppSettingsService.instance;
      await tester.runAsync(
        () => settings.saveMacAutoscrollPreferences(
          const MacAutoscrollPreferences(audioEnabled: true, speechRate: 1.05),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BibleExplorerScreen(
            themeMode: AppThemeMode.sepia,
            onThemeChanged: (_) {},
          ),
        ),
      );
      await _pumpUntilBibleExplorerReady(tester);
      await _pumpUntilText(tester, 'Speed 1.05×');

      final speed = find.byTooltip('Reading speed');
      final play = find.text('Play Bible');
      expect(tester.getCenter(speed).dx, closeTo(400, 1));
      expect(tester.getCenter(speed).dy, closeTo(tester.getCenter(play).dy, 1));
      expect(find.byTooltip('Previous chapter'), findsOneWidget);
      expect(find.byTooltip('Next chapter'), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-audio-loop')), findsOneWidget);

      tester.view.physicalSize = const Size(320, 700);
      await tester.pump();
      expect(tester.getCenter(speed).dx, closeTo(160, 1));
      expect(
        tester.getCenter(speed).dy,
        greaterThan(tester.getCenter(play).dy),
      );
      expect(tester.takeException(), isNull);

      Future<void> selectRate(String label) async {
        await tester.tap(speed);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      calls.clear();
      await selectRate('1.0× (Normal)');
      expect(find.text('Speed 1.0×'), findsOneWidget);
      expect(play, findsOneWidget);
      expect(calls.where((call) => call.method == 'play'), isEmpty);
      expect(calls.where((call) => call.method == 'seek'), isEmpty);
      expect(
        calls.where((call) => call.method == 'setRate').last.arguments['rate'],
        1.0,
      );

      await tester.tap(play);
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump();
        if (calls.any((call) => call.method == 'play')) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      expect(calls.where((call) => call.method == 'play'), isNotEmpty);
      expect(find.text('Pause'), findsOneWidget);

      calls.clear();
      await selectRate('1.25×');
      expect(find.text('Speed 1.25×'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
      expect(
        calls.where((call) => call.method == 'setRate').last.arguments['rate'],
        1.25,
      );
      expect(
        calls.where(
          (call) => ['load', 'play', 'pause', 'seek'].contains(call.method),
        ),
        isEmpty,
      );
      double? savedRate;
      for (var attempt = 0; attempt < 100; attempt++) {
        savedRate = await tester.runAsync(
          () async => (await settings.loadMacAutoscrollPreferences()).speechRate,
        );
        if (savedRate == 1.25) break;
        await tester.pump();
      }
      expect(savedRate, 1.25);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
    skip: !Platform.isMacOS,
  );
}
