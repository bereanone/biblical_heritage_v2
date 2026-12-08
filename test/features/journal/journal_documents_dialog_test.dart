import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import '../pdf/loading_pdf_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/journal/data/journal_file_locations.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_document_search.dart';
import 'package:studybible2/features/journal/presentation/journal_documents_dialog.dart';
import 'package:studybible2/features/pdf/pdf_review.dart';

void main() {
  test(
    'search uses displayed words and shows an excerpt near a body match',
    () {
      final entry = JournalDocumentSearchEntry(
        _note(
          'Bible study',
          html:
              '''
        <style>.invisible {color: red}</style>
        <p>${'Opening text. ' * 40}</p>
        <p>Grace<em>ful</em><br>hope&nbsp;&amp; joy [study]</p>
        <p hidden>hidden draft</p>
        <a href="https://example.com/hidden-url">Visible link</a>
      ''',
        ),
      );
      final query = JournalDocumentQuery('BIBLE  graceful hope   [study]');
      expect(query.matches(entry), isTrue);
      expect(
        query.preview(entry, locateMatch: true),
        contains('Graceful hope & joy'),
      );
      for (final term in ['invisible', 'hidden draft', 'hidden-url', '<em>']) {
        expect(JournalDocumentQuery(term).matches(entry), isFalse);
      }
    },
  );

  test(
    'saved file identity comes from the source reference, not the book title',
    () {
      final note = JournalDocument.row({
        'id': '1-1',
        'title': 'Book title',
        'html': '<p>Text</p>',
        'position': '{"independentHeading":true}',
        'revision': 1,
        'updated': 1,
        'word_original': jsonEncode({
          'name': 'Seven Thunders - Complete Manuscript.html',
          'path': '/documents/Seven Thunders - Complete Manuscript.html',
        }),
      });
      final entry = JournalDocumentSearchEntry(note);
      expect(entry.displayName, 'Seven Thunders - Complete Manuscript.html');
      expect(entry.fileType, 'HTML');
      expect(JournalDocumentQuery('Manuscript.html').matches(entry), isTrue);
      expect(
        note.originalFilePath,
        '/documents/Seven Thunders - Complete Manuscript.html',
      );
      expect(
        JournalDocumentSearchEntry(_note('No saved file')).fileType,
        'Not yet saved as a file',
      );
    },
  );

  testWidgets(
    'long filenames wrap and formats distinguish otherwise identical books',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const title = 'The Voice of God and the Seven Thunders of Truth';
      const filename =
          'The Voice of God and the Seven Thunders of Truth - Expanded Edition - Working Copy 4.docx';
      final word = _note(title, originalFileName: filename);
      final html = _note(
        title,
        id: '2-2',
        originalFileName: 'Seven Thunders - Complete Manuscript.html',
      );
      await _openPicker(
        tester,
        _JournalPickerRepository([word, html]),
        current: word,
      );
      final text = tester.widget<Text>(find.text(filename));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      expect(tester.getSize(find.text(filename)).height, greaterThan(30));
      expect(find.text('Word'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Seven Thunders - Complete Manuscript.html'),
        80,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HTML'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('finds title and body across folders and opens the result', (
    tester,
  ) async {
    final current = _note('Current', folderId: 1);
    final target = _note(
      'Evening reading',
      folderId: 3,
      html: '<p>A quiet <b>reminder</b> of hope.</p>',
    );
    final repository = _JournalPickerRepository([current, target]);
    JournalDocumentChoice? result;
    await _openPicker(
      tester,
      repository,
      current: current,
      onChoice: (choice) => result = choice,
    );

    expect(find.text('Current'), findsOneWidget);
    expect(find.text('Evening reading'), findsNothing);
    await tester.enterText(find.byType(TextField), 'EVENING reminder');
    await tester.pumpAndSettle();
    expect(find.text('Current'), findsNothing);
    expect(find.textContaining('Journal / Study / Evening'), findsOneWidget);
    expect(find.text('A quiet reminder of hope.'), findsOneWidget);

    // On a wide screen the first click selects; Open (or a second click)
    // opens the selected document.
    await tester.tap(find.text('Evening reading'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Evening reading'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Open'));
    await tester.pumpAndSettle();
    expect(result, (
      action: JournalDocumentAction.open,
      folderId: 3,
      document: target,
      recentPdf: null,
    ));
  });

  testWidgets('shows recent PDFs in Open and returns the selected PDF', (
    tester,
  ) async {
    final note = _note('Journal note');
    const pdfs = <RecentPdf>[
      (
        path: '/documents/Study - copy.pdf',
        name: 'Study - copy.pdf',
        lastUsed: null,
      ),
      (path: '/library/Study.pdf', name: 'Study.pdf', lastUsed: null),
      (path: '/library/Earlier.pdf', name: 'Earlier.pdf', lastUsed: null),
    ];
    JournalDocumentChoice? result;
    await _openPicker(
      tester,
      _JournalPickerRepository([note]),
      recentPdfs: Future.value(pdfs),
      onChoice: (choice) => result = choice,
    );
    // Recent PDFs share the one list with the documents.
    expect(find.text('Study - copy.pdf'), findsOneWidget);
    expect(find.text('Journal note'), findsOneWidget);
    expect(find.text('Earlier.pdf'), findsOneWidget);
    await tester.tap(find.text('PDFs'));
    await tester.pumpAndSettle();
    expect(find.text('Journal note'), findsNothing);
    expect(find.text('Earlier.pdf'), findsOneWidget);
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Journal note'), findsOneWidget);
    expect(find.text('Earlier.pdf'), findsNothing);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Study.pdf'),
      60,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    // A second click on the selected row opens it, like a double-click.
    await tester.tap(find.text('Study.pdf'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('Study.pdf'));
    await tester.pumpAndSettle();
    expect(result, (
      action: JournalDocumentAction.openRecentPdf,
      folderId: null,
      document: null,
      recentPdf: pdfs[1],
    ));
  });

  testWidgets('search and date filter include recently used PDFs', (
    tester,
  ) async {
    final pdfs = <RecentPdf>[
      (
        path: '/library/Elijah.pdf',
        name: 'Elijah.pdf',
        lastUsed: DateTime(2026, 4, 10, 19),
      ),
      (
        path: '/library/Other.pdf',
        name: 'Other.pdf',
        lastUsed: DateTime(2026, 4, 8),
      ),
      (
        path: '/library/Old bookmark.pdf',
        name: 'Old bookmark.pdf',
        lastUsed: null,
      ),
    ];
    await _openPicker(
      tester,
      _JournalPickerRepository([_note('Journal note')]),
      recentPdfs: Future.value(pdfs),
    );
    await tester.enterText(find.byType(TextField), 'old bookmark');
    await tester.pumpAndSettle();
    expect(find.text('Old bookmark.pdf'), findsOneWidget);
    expect(find.text('Elijah.pdf'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Find by date'));
    await tester.pumpAndSettle();
    expect(find.text('Find notes and PDFs by date'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Elijah.pdf'), findsOneWidget);
    expect(find.text('Other.pdf'), findsNothing);
    expect(find.text('Journal note'), findsNothing);
  });

  testWidgets(
    'uses the resolved PDF or saved copy folder when opening again',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await const JournalFileLocations(lastOpenedDirectory: '/old').save();
      const channel = MethodChannel('studybible/pdf_review');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const SizedBox();
            },
          ),
        ),
      );
      const recent = (
        path: '/old/Study.pdf',
        name: 'Study.pdf',
        lastUsed: null,
      );
      final engine = PdfrxEntryFunctions.instance;
      PdfrxEntryFunctions.instance = LoadingPdfEngine();
      addTearDown(() => PdfrxEntryFunctions.instance = engine);
      var closed = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'closeReader') {
          closed++;
          return null;
        }
        expect(call.method, 'openReader');
        expect(call.arguments['recentPath'], recent.path);
        return {'path': '/moved/Study.pdf', 'lease': 'first'};
      });
      Future<void> closeReader() async {
        await tester.runAsync(() async {
          for (
            var i = 0;
            i < 100 && find.byType(MobilePdfReview).evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        expect(find.byType(MobilePdfReview), findsOneWidget);
        await tester.tap(find.byTooltip('Close PDF'));
        await tester.pumpAndSettle();
      }

      final first = reviewPdf(
        context,
        title: 'Study',
        recent: recent,
        rememberJournalLocation: true,
      );
      await closeReader();
      await first;
      expect(
        await JournalFileLocations.pickerDirectory(opening: true),
        '/moved',
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'closeReader') {
          closed++;
          return null;
        }
        expect(call.method, 'openReader');
        expect(call.arguments['path'], '/moved/Study.pdf');
        return {'path': '/copies/Study - copy.pdf', 'lease': 'second'};
      });
      final second = reviewPdf(
        context,
        title: 'Study',
        file: File('/moved/Study.pdf'),
        rememberJournalLocation: true,
      );
      await closeReader();
      await second;
      expect(
        await JournalFileLocations.pickerDirectory(opening: true),
        '/copies',
      );
      expect(closed, 2);
    },
    skip: !Platform.isMacOS,
  );

  testWidgets('date finder matches created or modified day; rows show modified', (
    tester,
  ) async {
    final firstDay = DateTime(2026, 4, 7);
    final day = DateTime(2026, 4, 8);
    final changed = DateTime(2026, 5, 4);
    final repository = _JournalPickerRepository([
      _note('Edited later', created: day, updated: changed, folderId: 3),
      _note('One day earlier', created: firstDay),
      _note('Older ID', updated: day, id: 'legacy-document', folderId: 2),
    ]);
    await _openPicker(tester, repository);
    await tester.tap(find.byTooltip('Find by date'));
    await tester.pumpAndSettle();
    expect(find.text('Find notes by date'), findsOneWidget);
    final calendar = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(calendar.initialDate, changed);
    expect(calendar.selectableDayPredicate!(day), isTrue);
    expect(calendar.selectableDayPredicate!(DateTime(2026, 4, 20)), isFalse);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Edited later'), findsOneWidget);
    expect(find.text('Older ID'), findsNothing);
    expect(find.text('One day earlier'), findsNothing);
    final strings = MaterialLocalizations.of(
      tester.element(find.text('Edited later')),
    );
    Finder dateTip(String message) => find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == message,
    );
    expect(
      dateTip(
        'Modified ${strings.formatMediumDate(changed)}\n'
        'Created ${strings.formatMediumDate(day)}',
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'earlier');
    await tester.pumpAndSettle();
    expect(find.text('No matching notes'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear date filter'));
    await tester.pumpAndSettle();
    expect(find.text('One day earlier'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Study'), findsOneWidget);
    // An old document with no creation date shows only when it changed.
    await tester.enterText(find.byType(TextField), 'older');
    await tester.pumpAndSettle();
    expect(
      dateTip('Modified ${strings.formatMediumDate(day)}'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Trash and moving stay separate from search on a narrow dark screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 660);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final target = _note('Evening reading', folderId: 3);
      final repository = _JournalPickerRepository([target]);
      await _openPicker(tester, repository, theme: ThemeData.dark());
      final search = find.byType(TextField);
      expect(Theme.of(tester.element(search)).brightness, Brightness.dark);
      await tester.enterText(search, 'evening');
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move note to Trash'));
      await tester.pumpAndSettle();
      expect(find.text('No matching notes'), findsOneWidget);
      await tester.tap(find.text('Trash'));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Evening reading'), findsOneWidget);
      await tester.tap(find.byTooltip('Restore note'));
      await tester.pumpAndSettle();
      expect(find.text('Trash is empty'), findsOneWidget);
      await tester.tap(find.text('Back to documents'));
      await tester.pumpAndSettle();
      expect(find.text('Evening reading'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await _openPicker(tester, repository, current: target, moving: true);
      expect(search, findsNothing);
      expect(find.byTooltip('Find by date'), findsNothing);
      expect(find.text('Move here'), findsOneWidget);
      expect(find.byTooltip('Parent folder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Phone keyboard leaves search and matching notes tappable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(382, 678);
      const keyboard = FakeViewPadding(bottom: 362);
      tester.view.viewInsets = keyboard;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);

      final target = _note(
        'Evening reading',
        folderId: 3,
        html: '<p>Olive tree</p>',
      );
      final repository = _JournalPickerRepository([target]);
      JournalDocumentChoice? result;
      final theme = buildAppTheme(AppThemeMode.sepia);
      await _openPicker(
        tester,
        repository,
        theme: theme,
        onChoice: (choice) => result = choice,
      );
      final search = find.byType(TextField);
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Find by date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.enterText(search, 'olive');
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();

      expect(search.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Clear date filter').hitTestable(), findsOneWidget);
      final matchingNote = find.text('Evening reading').hitTestable();
      expect(matchingNote, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(matchingNote);
      await tester.pumpAndSettle();
      expect(result?.document, target);

      await _openPicker(
        tester,
        repository,
        theme: theme,
        onChoice: (choice) => result = choice,
      );
      await tester.tap(find.byTooltip('Open file options'));
      await tester.pumpAndSettle();
      expect(find.text('Open from Files…').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Word, RTF, Text, HTML & PDF…').hitTestable());
      await tester.pumpAndSettle();
      expect(result?.action, JournalDocumentAction.openWordOrPdf);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}

Future<void> _openPicker(
  WidgetTester tester,
  _JournalPickerRepository repository, {
  ThemeData? theme,
  JournalDocument? current,
  bool moving = false,
  Future<List<RecentPdf>>? recentPdfs,
  void Function(JournalDocumentChoice?)? onChoice,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final choice = await showDialog<JournalDocumentChoice>(
                context: context,
                builder: (_) => JournalDocumentsDialog(
                  repository: repository,
                  current: current,
                  moving: moving,
                  recentPdfs: recentPdfs,
                  onLocations: () async {},
                  onTrash: (note) async {
                    await repository.moveToTrash(note.id);
                    return current?.id;
                  },
                ),
              );
              onChoice?.call(choice);
            },
            child: const Text('Open picker'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open picker'));
  await tester.pumpAndSettle();
}

JournalDocument _note(
  String title, {
  String? id,
  String? originalFileName,
  String html = '',
  int? folderId,
  DateTime? created,
  DateTime? updated,
}) {
  final day = created ?? DateTime(2026, 4, 8, 0, 30);
  return JournalDocument(
    id: id ?? '${day.microsecondsSinceEpoch}-${title.hashCode.abs()}',
    title: title,
    html: html,
    updated: (updated ?? day).millisecondsSinceEpoch,
    revision: 1,
    folderId: folderId,
    originalFileName: originalFileName,
  );
}

class _JournalPickerRepository extends JournalRepository {
  _JournalPickerRepository(this.documents);

  final List<JournalDocument> documents;
  final _trashed = <String>{};

  @override
  Future<List<JournalFolder>> folders() async => const [
    JournalFolder(id: 1, name: 'Current folder'),
    JournalFolder(id: 2, name: 'Study'),
    JournalFolder(id: 3, name: 'Evening', parentId: 2),
  ];

  @override
  Future<List<JournalDocument>> list({String? contextKey}) async =>
      documents.where((note) => !_trashed.contains(note.id)).toList();

  @override
  Future<List<JournalDocument>> listTrash() async =>
      documents.where((note) => _trashed.contains(note.id)).toList();

  @override
  Future<void> moveToTrash(String id) async {
    _trashed.add(id);
  }

  @override
  Future<void> restoreFromTrash(String id) async {
    _trashed.remove(id);
  }
}
