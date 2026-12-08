import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_source_document_store.dart';
import '../pdf/loading_pdf_engine.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_editor.dart';
import 'package:studybible2/features/journal/presentation/journal_screen.dart';
import 'package:studybible2/features/sabbath_school/data/adult_lesson_repository.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _TemporarySupport extends PathProviderPlatform {
  _TemporarySupport(this.path);

  final String path;

  @override
  Future<String> getApplicationSupportPath() async => path;
}

class _TestWebView extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _TestEditor(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _TestEditorWidget(params);
}

class _TestEditor extends PlatformWebViewController {
  _TestEditor(super.params) : super.implementation();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {
    // Close reads the last received editor content when writing tools are offline.
    throw PlatformException(code: 'editor-offline');
  }
}

class _TestEditorWidget extends PlatformWebViewWidget {
  _TestEditorWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<void> _cacheLesson(JournalRepository repo, DateTime day) async {
  await repo.saveLessonReading(
    day.toIso8601String().substring(0, 10),
    'Lesson',
    jsonEncode({
      'date': '${day.day}/${day.month}/${day.year}',
      'title': 'Lesson',
      'content': '<p>Lesson</p>',
    }),
  );
}

void main() {
  testWidgets(
    'Recent PDFs and Files open the original PDF without text import',
    (tester) async {
      final temp = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('journal-pdf-reopen-'),
      ))!;
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final engine = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = LoadingPdfEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = engine);
      final paths = PathProviderPlatform.instance;
      final webView = WebViewPlatform.instance;
      PathProviderPlatform.instance = _TemporarySupport(temp.path);
      WebViewPlatform.instance = _TestWebView();
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = JournalRepository.instance;
      const pdf = MethodChannel('studybible/pdf_review');
      const files = MethodChannel('studybible/journal_files');
      final messenger = tester.binding.defaultBinaryMessenger;
      final reviews = <Map>[];
      final previews = <String>[];
      const printing = MethodChannel('studybible/journal_print');
      messenger.setMockMethodCallHandler(printing, (call) async {
        expect(call.method, 'pdfBytes');
        previews.add(call.arguments['html'] as String);
        return Uint8List.fromList('%PDF-1.7 fixture'.codeUnits);
      });
      messenger.setMockMethodCallHandler(pdf, (call) async {
        if (call.method == 'recentFiles')
          return [
            {'path': '/books/Cover.pdf', 'name': 'Cover.pdf'},
          ];
        // This deliberately rejects extractJournalText: opening must retain images.
        if (call.method == 'closeReader') return null;
        expect(call.method, 'openReader');
        reviews.add(Map.of(call.arguments as Map));
        return {
          'path': call.arguments['recentPath'] ?? call.arguments['path'],
          'lease': 'test-lease',
        };
      });
      messenger.setMockMethodCallHandler(files, (call) async {
        expect(call.method, 'open');
        return {'path': '/books/From Files.pdf'};
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(pdf, null);
        messenger.setMockMethodCallHandler(printing, null);
        messenger.setMockMethodCallHandler(files, null);
        if (webView != null) WebViewPlatform.instance = webView;
        await repo.withClosedDatabaseForRestore(
          () => temp.delete(recursive: true),
        );
        PathProviderPlatform.instance = paths;
      });
      final note = (await tester.runAsync(() async {
        final note = await repo.create(
          title: 'Current manuscript',
          html: '<p>Keep my artwork and writing</p>',
        );
        await _cacheLesson(repo, lessonDate(DateTime.now()));
        await repo.saveLayout({
          'document': note.id,
          'paneMode': 'journalOnly',
          'source': 3,
        });
        return note;
      }))!;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.macOS),
          home: JournalScreen(
            themeMode: AppThemeMode.night,
            onThemeChanged: (_) {},
          ),
        ),
      );
      Future<void> waitFor(Finder target) async {
        await tester.runAsync(() async {
          for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        expect(target, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
      }

      await waitFor(find.text('Current manuscript'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Open'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(find.text('Cover.pdf'));
      // First click selects the PDF; Open opens it.
      await tester.runAsync(() async {
        await tester.tap(find.text('Cover.pdf'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Open'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && reviews.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(reviews, hasLength(1));
      expect(reviews.single['recentPath'], '/books/Cover.pdf');
      // Let the documents window finish closing before the PDF appears.
      await tester.pump(const Duration(milliseconds: 300));
      await waitFor(find.byType(MobilePdfReview));
      expect(
        tester.widget<MobilePdfReview>(find.byType(MobilePdfReview)).file.path,
        '/books/Cover.pdf',
      );
      await tester.tap(find.byTooltip('Close PDF'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Open'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(find.text('Open from Files…'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Open from Files…'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && reviews.length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(reviews, hasLength(2));
      expect(reviews.last['path'], '/books/From Files.pdf');
      await waitFor(find.byType(MobilePdfReview));
      await tester.tap(find.byTooltip('Close PDF'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final saved = await repo.get(note.id);
        expect(saved.html, note.html);
        expect(saved.title, note.title);
        expect(await repo.list(), hasLength(1));
      });
      await tester.pumpAndSettle();
      expect(find.text('Current manuscript'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // An unrelated PDF must not offer to edit a different document.
      await tester.runAsync(() async {
        await tester.tap(find.text('Open'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(find.text('Cover.pdf'));
      // First click selects, the second opens.
      await tester.tap(find.text('Cover.pdf'));
      await tester.pump();
      await tester.tap(find.text('Cover.pdf'));
      await tester.pump(const Duration(milliseconds: 300));
      await waitFor(find.byType(MobilePdfReview));
      expect(find.text('Back to document'), findsNothing);
      expect(find.text('Edit manuscript'), findsNothing);
      await tester.tap(find.byTooltip('Close PDF'));
      await tester.pumpAndSettle();
      // A known source can be reopened without guessing or importing PDF text.
      await PdfSourceDocumentStore.link('/books/Cover.pdf', note.id);
      await tester.runAsync(() async {
        await tester.tap(find.text('Open'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(find.text('Cover.pdf'));
      // First click selects, the second opens.
      await tester.tap(find.text('Cover.pdf'));
      await tester.pump();
      await tester.tap(find.text('Cover.pdf'));
      await tester.pump(const Duration(milliseconds: 300));
      await waitFor(find.byType(MobilePdfReview));
      await tester.tap(find.byTooltip('Reading options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to document'));
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 && find.byType(MobilePdfReview).evaluate().isNotEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(find.byType(MobilePdfReview), findsNothing);
      expect(await PdfSourceDocumentStore.load('/books/Cover.pdf'), note.id);
      // Editing changes the existing document; Read renders the latest revision.
      tester
          .widget<JournalEditor>(find.byType(JournalEditor))
          .onChanged('<p>Revised manuscript text</p>', '{}');
      await tester.pump();
      tester
          .widget<JournalEditor>(find.byType(JournalEditor))
          .onFocusChanged(true);
      await tester.pump();
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.byTooltip('Save, print, export and more'), findsNothing);
      expect(find.text('Export…'), findsOneWidget);
      await tester.tap(find.text('Read'));
      await waitFor(find.byType(MobilePdfReview));
      expect(previews, hasLength(1));
      expect(previews.single, contains('Revised manuscript text'));
      final reading = tester.widget<MobilePdfReview>(
        find.byType(MobilePdfReview),
      );
      expect(reading.readingIdentity, 'journal:${note.id}');
      expect(reading.rememberReadingPosition, true);
      await tester.tap(find.byTooltip('Reading options'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<String> &&
              widget.value == 'sourceDocument',
        ),
      );
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 && find.byType(MobilePdfReview).evaluate().isNotEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      await tester.runAsync(() async {
        expect(await repo.list(), hasLength(1));
        expect(
          (await repo.get(note.id)).html,
          '<p>Revised manuscript text</p>',
        );
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    },
    skip: !Platform.isMacOS,
  );
}
