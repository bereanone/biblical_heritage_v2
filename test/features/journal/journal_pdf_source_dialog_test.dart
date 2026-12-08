import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_repository.dart';
import 'package:studybible2/features/journal/presentation/journal_pdf_source_dialog.dart';

JournalDocument _note(int index, {String? filename}) => JournalDocument(
  id: '$index',
  title: 'Manuscript $index',
  html: '<p>Study text $index: grace and hope.</p>',
  revision: 3,
  updated: index,
  originalFileName: filename,
);

Future<void> _open(
  WidgetTester tester,
  List<JournalDocument> notes, {
  String? current,
  ValueChanged<JournalDocument?>? onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await showDialog<JournalDocument>(
                context: context,
                builder: (_) => JournalPdfSourceDialog(
                  documents: notes,
                  currentDocumentId: current,
                ),
              );
              onResult?.call(result);
            },
            child: const Text('Choose source'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Choose source'));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 390.0, 900.0]) {
    testWidgets('source search and selection fit width $width', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final target = _note(
        17,
        filename: 'An unusually long original manuscript filename - study.docx',
      );
      final notes = [for (var i = 0; i < 100; i++) i == 17 ? target : _note(i)];
      JournalDocument? selected;
      await _open(tester, notes, current: '3', onResult: (v) => selected = v);
      expect(find.text('Current document · Journal document'), findsOneWidget);
      expect(find.text('Manuscript 3'), findsOneWidget);
      // Rows are lazy; an offscreen manuscript is still searchable.
      expect(find.text('Manuscript 17'), findsNothing);
      await tester.enterText(find.byType(TextField), 'unusually STUDY.DOCX');
      await tester.pumpAndSettle();
      expect(find.text('Manuscript 17'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Manuscript 17'));
      await tester.pumpAndSettle();
      expect(selected, same(target));
      expect(notes.first.id, '0'); // Picker never reorders its caller's list.
    });
  }

  testWidgets('body search, no matches, clear and cancel preserve documents', (
    tester,
  ) async {
    var returned = false;
    JournalDocument? selected;
    final notes = [_note(1), _note(2)];
    await _open(
      tester,
      notes,
      onResult: (v) {
        returned = true;
        selected = v;
      },
    );
    await tester.enterText(find.byType(TextField), 'grace Manuscript 1');
    await tester.pumpAndSettle();
    expect(find.text('Manuscript 1'), findsOneWidget);
    expect(find.text('Manuscript 2'), findsNothing);
    await tester.enterText(find.byType(TextField), 'missing phrase');
    await tester.pumpAndSettle();
    expect(find.text('No manuscripts match your search.'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear manuscript search'));
    await tester.pumpAndSettle();
    expect(find.text('Manuscript 1'), findsOneWidget);
    expect(find.text('Manuscript 2'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(returned, isTrue);
    expect(selected, isNull);
    expect(notes.first.html, '<p>Study text 1: grace and hope.</p>');
  });

  testWidgets('empty inventory explains how to get an editable source', (
    tester,
  ) async {
    await _open(tester, []);
    expect(
      find.text('No Journal documents yet. Open or create a manuscript first.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(JournalPdfSourceDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact height leaves results usable above the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await _open(tester, [for (var i = 0; i < 100; i++) _note(i)]);
    await tester.enterText(find.byType(TextField), 'Study text 17');
    await tester.pumpAndSettle();
    expect(find.text('Manuscript 17'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
