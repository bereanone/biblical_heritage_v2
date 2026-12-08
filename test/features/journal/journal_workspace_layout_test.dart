import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_page_setup.dart';
import 'package:studybible2/features/journal/presentation/journal_page_setup_dialog.dart';
import 'package:studybible2/features/journal/presentation/journal_workspace_layout.dart';

void main() {
  testWidgets('Page Setup fits a narrow dark-mode window', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    JournalPageSetup? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showJournalPageSetup(
                  context,
                  const JournalPageSetup(),
                );
              },
              child: const Text('Page Setup…'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Page Setup…'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text('Page Setup'), findsOneWidget);
    await tester.tap(find.text('Letter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A4').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Portrait'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Landscape').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Narrow (½ in)').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('None'));
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Header and footer').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Chapter title in header'));
    await tester.tap(find.text('Chapter title in header'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hide number on first page'));
    await tester.tap(find.text('Hide number on first page'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.text('Hide numbers on chapter-opening pages'),
    );
    await tester.tap(find.text('Hide numbers on chapter-opening pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(
      result,
      const JournalPageSetup(
        paper: JournalPaper.a4,
        landscape: true,
        margins: JournalMargins.narrow,
        pageNumbers: JournalPageNumbers.both,
        chapterHeaders: true,
        hideFirstNumber: true,
        hideChapterNumbers: true,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'phone tabs and full-width pane views retain editor and source states',
    (tester) async {
      var phoneSources = false, fraction = .55;
      var mode = JournalPaneMode.split;
      late StateSetter update;
      var editorMounts = 0, sourceMounts = 0;
      final editorController = TextEditingController();
      final sourceController = ScrollController();
      addTearDown(editorController.dispose);
      addTearDown(sourceController.dispose);
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return JournalWorkspaceLayout(
                  editor: _MountTracker(
                    onMount: () => editorMounts++,
                    child: TextField(
                      key: const ValueKey('test-journal-editor'),
                      controller: editorController,
                    ),
                  ),
                  sources: _MountTracker(
                    onMount: () => sourceMounts++,
                    child: ListView(
                      key: const ValueKey('test-journal-source'),
                      controller: sourceController,
                      children: List.generate(
                        80,
                        (i) => SizedBox(
                          height: 50,
                          child: Text('Source paragraph $i'),
                        ),
                      ),
                    ),
                  ),
                  mode: mode,
                  phoneSources: phoneSources,
                  fraction: fraction,
                  onPhoneSources: (value) =>
                      setState(() => phoneSources = value),
                  onFraction: (value) => setState(() => fraction = value),
                  onDragEnd: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Keep this draft');
      editorController.selection = const TextSelection(
        baseOffset: 5,
        extentOffset: 9,
      );
      sourceController.jumpTo(550);
      await tester.pump();
      tester.view.physicalSize = const Size(390, 800);
      await tester.pump();
      await tester.tap(find.text('Sources'));
      await tester.pump();
      expect(editorMounts, 1);
      expect(sourceMounts, 1);
      expect(sourceController.offset, 550);
      await tester.tap(find.text('Write'));
      await tester.pump();
      expect(editorController.text, 'Keep this draft');
      expect(
        editorController.selection,
        const TextSelection(baseOffset: 5, extentOffset: 9),
      );
      tester.view.physicalSize = const Size(1100, 800);
      final editorFinder = find.byKey(const ValueKey('test-journal-editor'));
      final sourceFinder = find.byKey(const ValueKey('test-journal-source'));
      update(() => mode = JournalPaneMode.sourcesOnly);
      await tester.pump();
      expect(editorFinder, findsNothing);
      expect(tester.getSize(sourceFinder).width, 1100);
      expect(sourceController.offset, 550);
      update(() => mode = JournalPaneMode.journalOnly);
      await tester.pump();
      expect(sourceFinder, findsNothing);
      expect(tester.getSize(editorFinder).width, 1100);
      update(() => mode = JournalPaneMode.split);
      await tester.pump();
      expect(tester.getSize(editorFinder).width, closeTo(605, 0.01));
      expect(tester.getSize(sourceFinder).width, closeTo(485, 0.01));
      expect(editorMounts, 1);
      expect(sourceMounts, 1);
      expect(sourceController.offset, 550);
      expect(editorController.text, 'Keep this draft');
      expect(
        editorController.selection,
        const TextSelection(baseOffset: 5, extentOffset: 9),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

class _MountTracker extends StatefulWidget {
  const _MountTracker({required this.onMount, required this.child});
  final VoidCallback onMount;
  final Widget child;
  @override
  State<_MountTracker> createState() => _MountTrackerState();
}

class _MountTrackerState extends State<_MountTracker> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
