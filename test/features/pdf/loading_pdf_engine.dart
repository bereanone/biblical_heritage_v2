import 'dart:async';
import 'package:pdfrx/pdfrx.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// Hold document loading so route tests verify opening without native rendering.
/// Actual rendering is checked in the installed app with the manuscript PDF.
class LoadingPdfEngine implements PdfrxEntryFunctions {
  @override
  Future<void> init() async {}
  @override
  Future<PdfDocument> openFile(
    String filePath, {
    PdfPasswordProvider? passwordProvider,
    bool firstAttemptByEmptyPassword = true,
    bool useProgressiveLoading = false,
  }) => Completer<PdfDocument>().future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Workspace recovery now performs real draft I/O before the first viewer opens.
Future<void> pumpPdfWorkspace(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 20));
      if (find.byType(PdfViewer).evaluate().isNotEmpty) return;
    }
  });
  expect(find.byType(PdfViewer), findsOneWidget);
}

class _EmptyPdfSupport extends PathProviderPlatform {
  @override
  Future<String> getApplicationSupportPath() async =>
      '/fixture/no-saved-pdf-drafts';
}

void stubPdfSupportDirectory() {
  final original = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _EmptyPdfSupport();
  addTearDown(() => PathProviderPlatform.instance = original);
}
