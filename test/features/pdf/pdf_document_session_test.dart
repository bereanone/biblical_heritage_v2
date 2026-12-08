import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_edit_history.dart';
import 'package:studybible2/features/pdf/pdf_document_actions.dart';
import 'package:studybible2/features/pdf/pdf_object_edit.dart';

import 'pdf_press_drag_test.dart' show SelectionTextEngine;

class _Support extends PathProviderPlatform {
  _Support(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

class _Engine extends SelectionTextEngine {
  final paths = <String>[];
  @override
  Future<PdfDocument> openFile(
    String path, {
    PdfPasswordProvider? passwordProvider,
    bool firstAttemptByEmptyPassword = true,
    bool useProgressiveLoading = false,
  }) {
    paths.add(path);
    return super.openFile(path);
  }
}

class _Editor extends PdfObjectEditor {
  @override
  Future<bool> canModify(PdfDocument document) async => true;
  @override
  Future<List<PdfEditableObject>> objects(
    PdfDocument document,
    int number,
  ) async => [];
}

Future<void> _ready(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 20));
      final modes = find.byType(PdfDocumentModeBar);
      if (modes.evaluate().isNotEmpty &&
          !tester.widget<PdfDocumentModeBar>(modes).busy &&
          find.byType(PdfViewer).evaluate().isNotEmpty &&
          tester
              .widget<PdfViewer>(find.byType(PdfViewer))
              .controller!
              .isReady) {
        break;
      }
    }
  });
  await tester.pumpAndSettle();
}

void main() {
  test(
    'reading never creates a draft or restores edits for changed source bytes',
    () async {
      final root = await Directory.systemTemp.createTemp('pdf-draft-identity-');
      addTearDown(() => root.delete(recursive: true));
      final source = await File(
        '${root.path}/source.pdf',
      ).writeAsString('%PDF-1.7 original');
      final drafts = Directory('${root.path}/drafts');
      expect(
        await PdfEditHistory.restoreExisting(source, drafts, source.path),
        isNull,
      );
      expect(await drafts.exists(), false);
      final history = await PdfEditHistory.open(source, drafts, source.path);
      await history.commit(Uint8List.fromList('%PDF-1.7 draft'.codeUnits));
      await source.writeAsString('%PDF-1.7 externally changed');
      expect(
        await PdfEditHistory.restoreExisting(source, drafts, source.path),
        isNull,
      );
      expect(await history.current.exists(), true);
    },
  );

  for (final saveSucceeds in [false, true]) {
    testWidgets(
      'reopening restores the same draft in Read, Edit and Save; saved=$saveSucceeds',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final originalEngine = PdfrxEntryFunctions.instance;
        final originalPaths = PathProviderPlatform.instance;
        final engine = _Engine();
        PdfrxEntryFunctions.instance = engine;
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('pdf-document-session-'),
        ))!;
        PathProviderPlatform.instance = _Support(root.path);
        final source = File('${root.path}/original.pdf');
        const original = '%PDF-1.7\n1981 is in the original';
        const edited = '%PDF-1.7\nthe date was deleted from this draft';
        final history = (await tester.runAsync(() async {
          await source.writeAsString(original);
          final result = await PdfEditHistory.open(
            source,
            Directory('${root.path}/PdfEditDrafts'),
            source.path,
          );
          await result.commit(Uint8List.fromList(edited.codeUnits));
          return result;
        }))!;
        addTearDown(() async {
          PdfrxEntryFunctions.instance = originalEngine;
          PathProviderPlatform.instance = originalPaths;
          await root.delete(recursive: true);
        });
        tester.view.physicalSize = const Size(1000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var originalSaves = 0;
        Uint8List? savedBytes;
        Widget workspace() => MaterialApp(
          home: MobilePdfReview(
            file: source,
            title: 'Original',
            allowInsert: false,
            allowEdit: true,
            rememberReadingPosition: false,
            objectEditor: _Editor(),
            onSaveCopy: () async {
              originalSaves++;
              return true;
            },
            onSaveEditedCopy: (bytes) async {
              savedBytes = bytes;
              return saveSucceeds;
            },
          ),
        );
        await tester.pumpWidget(workspace());
        await _ready(tester);
        expect(engine.paths, [history.current.path]);
        expect(find.text('Recovered unsaved PDF changes'), findsOneWidget);
        expect(find.text('Unsaved PDF draft'), findsOneWidget);
        expect(find.text('Original PDF'), findsNothing);
        await tester.tap(find.text('Edit'));
        await _ready(tester);
        await tester.tap(find.text('Read'));
        await _ready(tester);
        expect(engine.paths, [
          history.current.path,
        ], reason: 'Changing tools must not change PDF bytes');
        await tester.tap(find.text('Save copy…'));
        await _ready(tester);
        expect(
          originalSaves,
          0,
          reason: 'Read must save the displayed draft, not the original',
        );
        expect(savedBytes, edited.codeUnits);
        expect(
          find.text('Recovered unsaved PDF changes'),
          saveSucceeds ? findsNothing : findsOneWidget,
        );
        expect(
          find.text(saveSucceeds ? 'Saved PDF copy' : 'Unsaved PDF draft'),
          findsOneWidget,
        );
        final recovered = await tester.runAsync(
          () => PdfEditHistory.restoreExisting(
            source,
            Directory('${root.path}/PdfEditDrafts'),
            source.path,
          ),
        );
        expect(recovered!.dirty, !saveSucceeds);
        expect(await tester.runAsync(source.readAsString), original);
        // Reopening after a forced window loss must show the same dirty revision immediately.
        await tester.pumpWidget(const SizedBox());
        await _ready(tester);
        if (!saveSucceeds) {
          await tester.pumpWidget(workspace());
          await _ready(tester);
          expect(engine.paths.last, history.current.path);
          expect(find.text('Recovered unsaved PDF changes'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  }
}
