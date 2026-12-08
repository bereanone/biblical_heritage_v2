import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/study_location_notes.dart';
import 'package:studybible2/features/reader/presentation/tag_detail_screen.dart';
import 'package:studybible2/features/reader/presentation/tag_quick_apply_helper.dart';

Future<void> _installPathProviderMocks(Directory root) async {
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async => root.path);
}

Future<void> _clearUserDatabase(Directory root) async {
  await UserDatabase.instance.close();
  final dbPath = p.join(root.path, 'BiblicalHeritage', 'v2', 'user.db');
  for (final suffix in ['', '-wal', '-shm']) {
    final file = File('$dbPath$suffix');
    if (await file.exists()) await file.delete();
  }
}

Widget _screen({
  required Size size,
  required HashTagRepository repository,
  Future<void> Function(String)? onInsertIntoJournal,
}) {
  return MaterialApp(
    theme: ThemeData(fontFamily: 'Roboto'),
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(
        body: SizedBox.fromSize(
          size: size,
          child: HashTagDetailScreen(
            repository: repository,
            tag:
                '#A-very-long-tag-name-that-must-truncate-without-moving-actions',
            category: 'Long Category Name',
            fontScale: 1,
            onInsertIntoJournal: onInsertIntoJournal,
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    await fonts.load();
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory root;
  late HashTagRepository repository;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('tag_detail_header_');
    await _installPathProviderMocks(root);
  });

  setUp(() async {
    await _clearUserDatabase(root);
    repository = HashTagRepository();
    await repository.ensureSchema();
  });

  tearDownAll(() async {
    await _clearUserDatabase(root);
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  testWidgets('a study tag opens its editor and returns to the same popup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final journal = await tester.runAsync(
      () => JournalRepository.instance.database,
    );
    addTearDown(() => journal!.close());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStudyLocationNotes(
                context,
                JournalContext.verse(2, 20, 8, 'Exodus 20:8'),
                tags: const ['SabbathStudy', 'OtherTag'],
                reloadTags: () async => ['OtherTag'],
              ),
              child: const Text('Open study notes'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Open study notes'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Exodus 20:8'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '#SabbathStudy'), findsOneWidget);
    await tester.runAsync(() async {
      await StudyBibleDatabase.instance.loadBooks();
      await tester.tap(find.widgetWithText(ActionChip, '#SabbathStudy'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Back to notes and tags').hitTestable(), findsOneWidget);
    expect(find.text('#SabbathStudy').hitTestable(), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Back to notes and tags'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Exodus 20:8').hitTestable(), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '#OtherTag'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '#SabbathStudy'), findsNothing);
  });

  testWidgets('Journal insertion keeps the passages and omits sharing text', (
    tester,
  ) async {
    const size = Size(1024, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? received;
    MethodCall? clipboard;
    const richClipboard = MethodChannel('studybible/rich_clipboard');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(richClipboard, (call) async {
      clipboard = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(richClipboard, null));
    await tester.runAsync(() async {
      await StudyBibleDatabase.instance.loadBooks();
      await repository.addBibleRangeToTag(
        tag: '#A-very-long-tag-name-that-must-truncate-without-moving-actions',
        category: 'Long Category Name',
        bookNumber: 1,
        chapter: 1,
        verseStart: 8,
        verseEnd: 8,
      );
      await tester.pumpWidget(
        _screen(
          size: size,
          repository: repository,
          onInsertIntoJournal: (html) async => received = html,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Export list'));
    await tester.pumpAndSettle();
    expect(find.text('List copied to the clipboard.'), findsOneWidget);
    expect((clipboard?.arguments as Map)['text'], contains('Shared from'));
    await tester.tap(find.byTooltip('Insert tag list into Journal'));
    await tester.pumpAndSettle();
    expect(received, contains('Genesis 1:8'));
    expect(received, contains('God called the firmament Heaven'));
    expect(received, isNot(contains('Shared from')));
    expect(received, isNot(contains('BiblicalHeritage.net')));
  });

  testWidgets('Add entry follows the selected verse and numbers move entries', (
    tester,
  ) async {
    const size = Size(1024, 1366);
    const tag =
        '#A-very-long-tag-name-that-must-truncate-without-moving-actions';
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const audioGlobal = MethodChannel('xyz.luan/audioplayers.global');
    const audioEvents = MethodChannel('xyz.luan/audioplayers.global/events');
    const audioPlayers = MethodChannel('xyz.luan/audioplayers');
    final playerEvents = <MethodChannel>[];
    final audioDisposed = Completer<void>();
    var disposedPlayers = 0;
    messenger.setMockMethodCallHandler(audioGlobal, (_) async => null);
    messenger.setMockMethodCallHandler(audioEvents, (_) async => null);
    messenger.setMockMethodCallHandler(audioPlayers, (call) async {
      if (call.method == 'create') {
        final id = (call.arguments as Map)['playerId'];
        final channel = MethodChannel('xyz.luan/audioplayers/events/$id');
        messenger.setMockMethodCallHandler(channel, (_) async => null);
        playerEvents.add(channel);
      }
      if (call.method == 'dispose' &&
          ++disposedPlayers == playerEvents.length) {
        audioDisposed.complete();
      }
      return null;
    });
    addTearDown(() {
      for (final channel in [
        audioGlobal,
        audioEvents,
        audioPlayers,
        ...playerEvents,
      ]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    await tester.runAsync(() async {
      await StudyBibleDatabase.instance.loadBooks();
      for (final verse in [8, 9, 10]) {
        await repository.addBibleRangeToTag(
          tag: tag,
          bookNumber: 1,
          chapter: 1,
          verseStart: verse,
          verseEnd: verse,
        );
      }
      await tester.pumpWidget(_screen(size: size, repository: repository));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.byTooltip('Add entry')));
    await tester.pumpAndSettle();
    expect(find.text('Add note after entry 2'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'An inserted note');
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    final inserted = await tester.runAsync(() => repository.loadEntries(tag));
    expect(inserted!.map((entry) => entry.verse), [8, 9, 0, 10]);
    expect(inserted[2].noteText, 'An inserted note');
    expect(find.byTooltip('Move entry 4 to another position'), findsOneWidget);

    await tester.runAsync(
      () => tester.tap(find.byTooltip('Move entry 3 to another position')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Move entry 3'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '1');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Move'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(find.text('Move entry 3'), findsNothing);
    expect(find.textContaining('Could not move the entry'), findsNothing);
    final reordered = await tester.runAsync(() => repository.loadEntries(tag));
    expect(reordered!.map((entry) => entry.verse), [0, 8, 9, 10]);
    expect(reordered.first.id, inserted[2].id);
    await tester.runAsync(
      () => audioDisposed.future.timeout(const Duration(seconds: 10)),
    );
  });

  for (final size in [const Size(430, 932), const Size(1024, 1366)]) {
    testWidgets('List actions remain accessible at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_screen(size: size, repository: repository));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('#A-very-long-tag-name'), findsOneWidget);
      expect(find.byTooltip('Instructions'), findsOneWidget);
      expect(find.byTooltip('Add entry').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('More list actions'), findsNothing);
      expect(find.byTooltip('Export list').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Delete list').hitTestable(), findsOneWidget);
      expect(find.text('Export list'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('List settings'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('List name'), findsOneWidget);
      expect(find.text('Folder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'portrait entries keep wide reading text below scrolling actions',
    (tester) async {
      const size = Size(360, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await StudyBibleDatabase.instance.loadBooks();
        await repository.addBibleRangeToTag(
          tag:
              '#A-very-long-tag-name-that-must-truncate-without-moving-actions',
          category: 'Long Category Name',
          bookNumber: 66,
          chapter: 9,
          verseStart: 19,
          verseEnd: 19,
        );
        await tester.pumpWidget(_screen(size: size, repository: repository));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      final verse = find.textContaining('For their power');
      expect(verse, findsOneWidget);
      final verseRect = tester.getRect(verse);
      expect(verseRect.width, greaterThan(234));
      expect(
        tester.getRect(find.byTooltip('Edit item')).bottom,
        lessThan(verseRect.top),
      );
      expect(find.text('Move\nup'), findsOneWidget);
      expect(find.text('Move\ndown'), findsOneWidget);
      expect(find.text('Trash').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.byTooltip('Move to Trash')).right,
        lessThanOrEqualTo(verseRect.right),
      );
      expect(find.byType(Scrollbar), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
