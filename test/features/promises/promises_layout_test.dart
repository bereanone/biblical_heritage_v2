import 'dart:convert';
import 'dart:io';
import 'package:studybible2/features/promises/presentation/promises_audio.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_session.dart';
import '../reader/presentation/tag_playback/tag_playback_fakes.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/promises/presentation/promise_topic_groups.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/promises_dialog.dart';

void main() {
  setUpAll(() async {
    final roboto = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    final playfair = FontLoader('PlayfairDisplay')
      ..addFont(rootBundle.load('assets/fonts/PlayfairDisplay-Regular.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await roboto.load();
    await playfair.load();
  });
  test(
    'all original topics have a browsing family without changing their keys',
    () {
      final rows =
          jsonDecode(File('assets/promises/promises.json').readAsStringSync())
              as List;
      final topics = rows.map((r) => r['category'] as String).toSet();
      final grouped = groupPromiseTopics(topics);
      expect(grouped.values.expand((v) => v).toSet(), topics);
      expect(grouped['My Categories'], isNull);
      expect(grouped['Knowing God'], contains('A Loving God'));
      expect(grouped['Comfort and Hope'], contains('A Song in the Night'));
      expect(groupPromiseTopics(['My Family'])['My Categories'], ['My Family']);
    },
  );
  late Map<String, String> settings;
  late List<dynamic> rows;
  PromisesRepository repository() => PromisesRepository(
    loadContent: () async => jsonEncode(rows),
    loadSetting: (key) async => settings[key],
    saveSetting: (key, value) async {
      settings[key] = value;
    },
  );
  setUp(() {
    settings = {};
    rows =
        jsonDecode(File('assets/promises/promises.json').readAsStringSync())
            as List;
  });

  testWidgets('passage visit and reopening retain entry and shuffle history', (
    tester,
  ) async {
    rows = rows.take(3).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<int>(
                context: context,
                builder: (_) => PromisesDialog(
                  repository: repository(),
                  resolvePassage: (_) async => 1234,
                ),
              ),
              child: const Text('P'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('P'));
    await tester.pumpAndSettle();
    final current = settings[PromisesRepository.currentKey];
    final history = settings[PromisesRepository.shuffleKey];
    final number = (jsonDecode(current!) as Map)['number'];
    final row = rows.firstWhere((r) => r['promise_number'] == number);
    await tester.ensureVisible(find.text(row['reference'] as String));
    await tester.tap(find.text(row['reference'] as String));
    await tester.pumpAndSettle();
    expect(find.byType(PromisesDialog), findsNothing);
    await tester.tap(find.text('P'));
    await tester.pumpAndSettle();
    expect(settings[PromisesRepository.currentKey], current);
    expect(settings[PromisesRepository.shuffleKey], history);
    expect(find.text(row['problem'] as String), findsOneWidget);
    await tester.tap(find.text('I need another promise'));
    await tester.pumpAndSettle();
    expect(settings[PromisesRepository.currentKey], isNot(current));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'new promise resets scrolled content while controls remain reachable',
    (tester) async {
      rows = [
        for (var i = 1; i <= 2; i++)
          {
            'promise_number': i,
            'category': 'Business',
            'problem': 'Question $i ' * 80,
            'promise_text': 'Verse $i',
            'reference': 'Ps. 112:7',
            'prayer': 'Prayer $i ' * 80,
          },
      ];
      await tester.binding.setSurfaceSize(const Size(700, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PromisesDialog(repository: repository())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      ScrollableState scroll() => tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll().position.pixels, greaterThan(0));
      expect(find.text('I need another promise').hitTestable(), findsOneWidget);
      await tester.tap(find.text('I need another promise'));
      await tester.pumpAndSettle();
      expect(scroll().position.pixels, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'bottom return control restores the exact promise and scrolled position',
    (tester) async {
      rows = [
        {
          'promise_number': 1,
          'category': 'Hope',
          'problem': 'A long question. ' * 80,
          'promise_text': 'The promise',
          'reference': 'Ps. 112:7',
          'prayer': 'A long prayer. ' * 80,
        },
      ];
      PromiseReturnPosition? position;
      late StateSetter update;
      Future<void> open(
        BuildContext context, {
        PromiseReturnPosition? returning,
      }) async {
        await showDialog<int>(
          context: context,
          builder: (_) => PromisesDialog(
            repository: repository(),
            resolvePassage: (_) async => 1234,
            returnPosition: returning,
            onOpenPassage: (value) => update(() => position = value),
          ),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => open(context),
                      child: const Text('P'),
                    ),
                    if (position != null)
                      PromiseReturnBar(
                        position: position!,
                        onReturn: (saved) => open(context, returning: saved),
                        onDismiss: () => update(() => position = null),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('P'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ps. 112:7'));
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final offset = scroll.position.pixels;
      expect(offset, greaterThan(0));
      await tester.tap(find.text('Ps. 112:7'));
      await tester.pumpAndSettle();
      expect(position!.scrollOffset, offset);
      await tester.tap(find.text('Back to promise · Ps. 112:7'));
      await tester.pumpAndSettle();
      final returned = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(returned.position.pixels, offset);
      expect(find.text('The promise'), findsOneWidget);
      await tester.tap(find.byTooltip('Close promises'));
      await tester.pumpAndSettle();

      expect(find.byType(PromiseReturnBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'banner X dismisses the return affordance without leaving the Bible passage',
    (tester) async {
      var visible = true;
      var returned = false;
      const position = PromiseReturnPosition(
        number: 1,
        reference: 'Ps. 112:7',
        scrollOffset: 24,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, update) => Scaffold(
              body: Column(
                children: [
                  const Text('Bible passage remains here'),
                  if (visible)
                    PromiseReturnBar(
                      position: position,
                      onReturn: (_) => returned = true,
                      onDismiss: () => update(() => visible = false),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Dismiss return to promise'));
      await tester.pumpAndSettle();
      expect(find.byType(PromiseReturnBar), findsNothing);
      expect(find.text('Bible passage remains here'), findsOneWidget);
      expect(returned, isFalse);
    },
  );

  testWidgets(
    'reference speaker plays and finished reading removes stop control',
    (tester) async {
      rows = [rows.first];
      final h = Harness([fakeItem(0)], includeNotes: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PromisesDialog(
              repository: repository(),
              openAudio: (_) async => PromiseAudio(
                TagPlaybackSession(tag: 'Promise', controller: h.controller),
                'Full verse',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop audio'), findsNothing);
      await tester.tap(find.byTooltip('Read verse aloud'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Stop audio'), findsOneWidget);
      h.player.finishCurrent();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop audio'), findsNothing);
      expect(find.byTooltip('Read verse aloud'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  for (final size in [
    const Size(1024, 728),
    const Size(500, 700),
    const Size(400, 600),
  ]) {
    testWidgets('compact original entry fits without clipped header at $size', (
      tester,
    ) async {
      rows = [rows.firstWhere((r) => r['reference'] == 'Matt. 28:18')];
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final capture = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(AppThemeMode.night),
          home: RepaintBoundary(
            key: capture,
            child: Scaffold(body: PromisesDialog(repository: repository())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Open in Bible · saved in reading history'),
        findsNothing,
      );
      expect(find.text(rows.single['category'] as String), findsNothing);
      expect(find.text('How to claim'), findsNothing);
      expect(find.text('Ask · Believe\nClaim'), findsOneWidget);
      expect(find.text('Suggested prayer'), findsOneWidget);
      expect(
        tester.getSize(find.byType(Dialog)).width,
        greaterThan(size.width * .9),
      );
      expect(find.byTooltip('Close promises').hitTestable(), findsOneWidget);
      expect(find.text('I need another promise').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (size.width == 1024) {
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scroll.position.maxScrollExtent, 0);
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '/tmp/promises-compact-preview.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.text('Ask · Believe\nClaim'));
      await tester.pumpAndSettle();
      expect(find.text(rows.single['how_to_claim'] as String), findsOneWidget);
    });
  }
}
