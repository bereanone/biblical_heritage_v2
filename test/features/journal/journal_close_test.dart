import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/journal/data/journal_document_file.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_editor.dart';
import 'package:studybible2/features/journal/presentation/journal_lesson_source.dart';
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
  testWidgets('body paste cannot edit the title, and short title paste works', (
    tester,
  ) async {
    final temp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('journal-title-paste-'),
    ))!;
    final paths = PathProviderPlatform.instance;
    final webView = WebViewPlatform.instance;
    PathProviderPlatform.instance = _TemporarySupport(temp.path);
    WebViewPlatform.instance = _TestWebView();
    SharedPreferences.setMockInitialValues({});
    final repo = JournalRepository.instance;
    final messenger = tester.binding.defaultBinaryMessenger;
    var clipboard = 'First paragraph\nSecond paragraph';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': clipboard} : null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      if (webView != null) WebViewPlatform.instance = webView;
      await repo.withClosedDatabaseForRestore(
        () => temp.delete(recursive: true),
      );
      PathProviderPlatform.instance = paths;
    });

    final id = (await tester.runAsync(() async {
      final note = await repo.create(title: 'tithe');
      await _cacheLesson(repo, lessonDate(DateTime.now()));
      await repo.saveLayout({
        'document': note.id,
        'paneMode': 'journalOnly',
        'source': 3,
      });
      return note.id;
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: JournalScreen(
          themeMode: AppThemeMode.night,
          onThemeChanged: (_) {},
        ),
      ),
    );
    final field = find.byType(EditableText);
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && field.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });

    await tester.tap(field);
    await tester.pump();
    final title = tester.widget<EditableText>(field).controller;
    void paste() => Actions.invoke(
      tester.element(field),
      const PasteTextIntent(SelectionChangedCause.keyboard),
    );
    paste();
    await tester.pump();
    expect(title.text, 'tithe');

    final editor = tester.widget<JournalEditor>(find.byType(JournalEditor));
    editor.onInteraction();
    clipboard = 'flattened paste';
    paste();
    await tester.pump();
    expect(title.text, 'tithe');

    await tester.tap(field);
    title.selection = TextSelection(
      baseOffset: 0,
      extentOffset: title.text.length,
    );
    clipboard = 'Tithe study';
    await tester.runAsync(() async {
      paste();
      await tester.pump();
      editor.onChanged('<p>First paragraph</p><p>Second paragraph</p>', '{}');
      await tester.pump();
      for (var i = 0; i < 100; i++) {
        final saved = await repo.get(id);
        if (saved.html.contains('Second paragraph')) {
          expect(saved.title, 'Tithe study');
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('The editor did not save the note body.');
    });
    expect(title.text, 'Tithe study');
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(TextButton, 'Dictionary'));
      await tester.pump();
      await repo.layout();
    });
    await tester.pump();
    expect(find.text('Webster’s 1828'), findsOneWidget);
    expect(find.text('Tithe study'), findsOneWidget);

    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();
    expect(find.text('Webster’s 1828'), findsOneWidget);
    await tester.tap(find.text('Write'));
    await tester.pump();
    expect(find.text('Tithe study'), findsOneWidget);

    final writingArea = find.byType(JournalEditor);
    final bodyState = tester.state(writingArea);
    final previousHeight = tester.getSize(writingArea).height;
    tester.view.viewInsets = const FakeViewPadding(bottom: 410);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.text('Dictionary'), findsNothing);
    expect(find.text('Sources'), findsNothing);
    // A narrow Mac window still retains its document actions while typing.
    expect(
      find.text('Tithe study'),
      Platform.isMacOS ? findsOneWidget : findsNothing,
    );
    expect(find.text('Saved on this device'), findsNothing);
    expect(tester.widget<JournalEditor>(writingArea).keyboardWriting, isTrue);
    expect(tester.state(writingArea), same(bodyState));
    // The document name now sits in the top bar instead of its own row, so
    // the resting writing area is already taller before the keyboard opens.
    expect(
      tester.getSize(writingArea).height,
      greaterThan(previousHeight - 280),
    );

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text('Tithe study'), findsOneWidget);
    expect(tester.widget<JournalEditor>(writingArea).keyboardWriting, isFalse);
    expect(tester.state(writingArea), same(bodyState));

    await tester.tap(field);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 410);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(tester.widget<EditableText>(field).controller.text, 'Tithe study');
    expect(tester.state(writingArea), same(bodyState));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Quarterly opens today even when an archived date was saved', (
    tester,
  ) async {
    final temp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('quarterly-today-'),
    ))!;
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TemporarySupport(temp.path);
    SharedPreferences.setMockInitialValues({});
    final repo = JournalRepository.instance;
    addTearDown(() async {
      AdultLessonRepository.instance.stopUpdates();
      await repo.withClosedDatabaseForRestore(() async {
        await temp.delete(recursive: true);
      });
      PathProviderPlatform.instance = paths;
    });
    final today = lessonDate(DateTime.now());
    final previous = today.subtract(const Duration(days: 1));
    await tester.runAsync(() async {
      await _cacheLesson(repo, today);
      await _cacheLesson(repo, previous);
      await repo.saveLayout({
        'document': null,
        'source': 2,
        'paneMode': 'sourcesOnly',
        'lessonDay': previous.toIso8601String(),
      });
    });

    for (final lessonOnly in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(lessonOnly),
          home: JournalScreen(
            themeMode: AppThemeMode.night,
            onThemeChanged: (_) {},
            lessonOnly: lessonOnly,
          ),
        ),
      );
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 && find.byType(JournalLessonSource).evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(
        tester
            .widget<JournalLessonSource>(find.byType(JournalLessonSource))
            .date,
        today,
      );
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Previous day'));
        await tester.pump();
        await repo.layout();
      });
      expect(
        tester
            .widget<JournalLessonSource>(find.byType(JournalLessonSource))
            .date,
        previous,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    AdultLessonRepository.instance.stopUpdates();
  });

  testWidgets(
    'linked Word close handles cancel, failed and successful save, and discard',
    (tester) async {
      final temp = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('journal-close-'),
      ))!;
      final paths = PathProviderPlatform.instance;
      final webView = WebViewPlatform.instance;
      PathProviderPlatform.instance = _TemporarySupport(temp.path);
      WebViewPlatform.instance = _TestWebView();
      SharedPreferences.setMockInitialValues({});
      final repo = JournalRepository.instance;
      const files = MethodChannel('studybible/journal_files');
      const original = {'name': 'Study.docx', 'bookmark': 'test'};
      var saveCount = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(files, (call) async {
        expect(call.method, 'replaceOriginalDocument');
        expect((call.arguments as Map)['original'], original);
        if (++saveCount == 1) {
          throw PlatformException(
            code: 'external-change',
            message: 'File changed elsewhere.',
          );
        }
        return original;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(files, null);
        if (webView != null) WebViewPlatform.instance = webView;
        await repo.withClosedDatabaseForRestore(() async {
          await temp.delete(recursive: true);
        });
        PathProviderPlatform.instance = paths;
      });

      const saved = JournalDocumentFile(
        title: 'Saved study',
        html: '<p><strong>Original</strong></p>',
        links: [],
        annotations: [],
      );
      const layout = {
        'paneMode': 'journalOnly',
        'source': 2,
        'lessonDay': '2026-11-17',
      };
      final id = (await tester.runAsync(() async {
        final note = await repo.create(
          title: saved.title,
          html: saved.html,
          wordOriginal: '{"name":"Study.docx","bookmark":"test"}',
          originalSnapshot: saved.encode(),
        );
        await repo.save(
          note,
          title: 'First edit',
          html: '<p>My draft</p>',
          position: '{}',
        );
        await _cacheLesson(repo, lessonDate(DateTime.now()));
        await repo.saveLayout({...layout, 'document': note.id});
        return note.id;
      }))!;
      // Use the app's font to check the desktop toolbar's measured width.
      await (FontLoader('Roboto')..addFont(
            Future.value(
              ByteData.sublistView(
                File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync(),
              ),
            ),
          ))
          .load();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: ThemeData(
            brightness: Brightness.dark,
            platform: TargetPlatform.macOS,
            fontFamily: 'Roboto',
          ),
          home: const Scaffold(body: Text('Home')),
        ),
      );
      void openJournal() {
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => JournalScreen(
              themeMode: AppThemeMode.night,
              onThemeChanged: (_) {},
            ),
          ),
        );
      }

      openJournal();

      Future<void> waitFor(Finder finder) async {
        await tester.runAsync(() async {
          for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        expect(finder, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
      }

      Future<void> closeDocument({bool viaMenu = true}) async {
        if (viaMenu) {
          await tester.tap(find.byTooltip('Save, print, export and more'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }
        await tester.runAsync(() async {
          await tester.tap(find.text('Close Document'));
          await tester.pump(const Duration(milliseconds: 400));
        });
      }

      final prompt = find.text('Save changes to “Study.docx”?');
      final closed = find.text('No document open');
      await waitFor(find.text('First edit'));
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(prompt);
      await tester.runAsync(() async {
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      });
      await waitFor(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              widget.message == 'Save, print, export and more' &&
              widget.child is TextButton &&
              (widget.child! as TextButton).onPressed != null,
        ),
      );
      expect(find.text('First edit'), findsOneWidget);
      expect(saveCount, 0);

      await closeDocument();
      await waitFor(prompt);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(find.text('File changed elsewhere.'));
      expect(find.text('First edit'), findsOneWidget);
      expect(saveCount, 1);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1915, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pump();
      expect(find.byTooltip('Save, print, export and more'), findsNothing);
      final open = find.widgetWithText(TextButton, 'Open');
      for (final label in [
        'Close Document',
        'Move to Folder…',
        if (Platform.isMacOS || Platform.isIOS) 'Save to Existing File…',
        'Save As…',
        'Export…',
        'Page Setup…',
        if (Platform.isMacOS) 'Print…',
        'Version History…',
        'Default Save Format…',
      ]) {
        final command = find.widgetWithText(TextButton, label);
        expect(command, findsOneWidget);
        expect(
          tester.getCenter(command).dy,
          greaterThanOrEqualTo(tester.getCenter(open).dy),
          reason: '$label may wrap but must stay visible at 1915 px',
        );
        final bounds = tester.getRect(command);
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(1915));
        expect(
          bounds.bottom,
          lessThan(160),
          reason: '$label stays in the toolbar',
        );
      }
      expect(tester.takeException(), isNull);
      await closeDocument(viaMenu: false);
      await waitFor(prompt);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(closed);
      expect(saveCount, 2);
      await tester.runAsync(() async {
        final baseline = (await repo.savedFile(id))!.snapshot!;
        expect(
          JournalDocumentFile.decodeSavedSnapshot(baseline).title,
          'First edit',
        );
        final fresh = await repo.get(id);
        await repo.save(
          fresh,
          title: 'Second edit',
          html: '<p>Discard me</p>',
          position: '{}',
        );
        await repo.saveLayout({...layout, 'document': id});
      });

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      openJournal();
      tester.view.physicalSize = const Size(1000, 800);
      await tester.pump();
      await waitFor(find.text('Second edit'));
      await closeDocument();
      await waitFor(prompt);
      await tester.runAsync(() async {
        await tester.tap(find.text('Don’t Save'));
        await tester.pump(const Duration(milliseconds: 400));
      });
      await waitFor(closed);
      expect(saveCount, 2);
      await tester.runAsync(() async {
        expect((await repo.get(id)).html, '<p>My draft</p>');
        expect((await repo.get(id)).title, 'First edit');
        expect((await repo.recovery(id)).first['html'], '<p>Discard me</p>');
      });
    },
    skip: !Platform.isMacOS,
  );
}
