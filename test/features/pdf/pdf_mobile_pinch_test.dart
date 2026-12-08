import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/features/pdf/mobile_pdf_review.dart';
import 'package:studybible2/features/pdf/pdf_page_overview.dart';
import 'loading_pdf_engine.dart';

// Geometry-only document: exercises the real viewer's two-touch gesture path
// without treating mocked rendering as proof of native iOS PDF rendering.
class GestureDocument implements PdfDocument {
  @override
  String get sourceName => 'mobile-gesture-fixture';
  @override
  PdfPermissions? get permissions => null;
  @override
  bool get isEncrypted => false;
  @override
  Stream<PdfDocumentEvent> get events => const Stream.empty();
  @override
  late final List<PdfPage> pages = [GesturePage(this)];
  @override
  Future<void> dispose() async {}
  @override
  Future<List<PdfOutlineNode>> loadOutline() async => [];
  @override
  Future<void> loadPagesProgressively<T>({
    PdfPageLoadingCallback<T>? onPageLoadProgress,
    T? data,
    Duration loadUnitDuration = const Duration(milliseconds: 250),
  }) async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class GesturePage implements PdfPage {
  GesturePage(this.document);
  @override
  final PdfDocument document;
  @override
  int get pageNumber => 1;
  @override
  double get width => 600;
  @override
  double get height => 900;
  @override
  PdfPageRotation get rotation => PdfPageRotation.none;
  @override
  bool get isLoaded => false;
  @override
  PdfPageRenderCancellationToken createCancellationToken() => GestureToken();
  @override
  Future<PdfImage?> render({
    int x = 0,
    int y = 0,
    int? width,
    int? height,
    double? fullWidth,
    double? fullHeight,
    int? backgroundColor,
    PdfPageRotation? rotationOverride,
    PdfAnnotationRenderingMode annotationRenderingMode =
        PdfAnnotationRenderingMode.annotationAndForms,
    int flags = PdfPageRenderFlags.none,
    PdfPageRenderCancellationToken? cancellationToken,
  }) async => null;
  @override
  Future<PdfPageRawText?> loadText() async => null;
  @override
  Future<List<PdfLink>> loadLinks({
    bool compact = false,
    bool enableAutoLinkDetection = true,
  }) async => [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class GestureToken implements PdfPageRenderCancellationToken {
  @override
  bool isCanceled = false;
  @override
  void cancel() {
    isCanceled = true;
  }
}

class GestureEngine extends LoadingPdfEngine {
  final document = GestureDocument();
  @override
  Future<PdfDocument> openFile(
    String path, {
    PdfPasswordProvider? passwordProvider,
    bool firstAttemptByEmptyPassword = true,
    bool useProgressiveLoading = false,
  }) async => document;
}

void main() {
  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets(
      'phone width $width keeps full width and accepts pinch out and pinch in',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final engine = PdfrxEntryFunctions.instance;
        PdfrxEntryFunctions.instance = GestureEngine();
        addTearDown(() => PdfrxEntryFunctions.instance = engine);
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              home: MobilePdfReview(
                file: File('/fixture/mobile.pdf'),
                title: 'Phone PDF',
                allowInsert: false,
                allowEdit: false,
                rememberReadingPosition: false,
              ),
            ),
          );
          await pumpPdfWorkspace(tester);
          await tester.pumpAndSettle();
          final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
          expect(viewer.params.scaleEnabled, true);
          expect(viewer.params.panEnabled, true);
          expect(find.byType(PdfPageOverview), findsNothing);
          expect(find.byType(PdfNavigationPanel), findsNothing);
          expect(tester.getSize(find.byType(PdfViewer)).width, width);
          expect(viewer.controller!.isReady, true);
          final before = viewer.controller!.currentZoom;
          final center = tester.getCenter(find.byType(PdfViewer));
          final left = await tester.createGesture(
            pointer: 1,
            kind: PointerDeviceKind.touch,
          );
          final right = await tester.createGesture(
            pointer: 2,
            kind: PointerDeviceKind.touch,
          );
          await left.down(center - const Offset(40, 0));
          await right.down(center + const Offset(40, 0));
          await tester.pump();
          await left.moveTo(center - const Offset(80, 0));
          await right.moveTo(center + const Offset(80, 0));
          await tester.pump();
          final enlarged = viewer.controller!.currentZoom;
          expect(enlarged, greaterThan(before * 1.3));
          await left.moveTo(center - const Offset(45, 0));
          await right.moveTo(center + const Offset(45, 0));
          await tester.pump();
          expect(viewer.controller!.currentZoom, lessThan(enlarged));
          await left.up();
          await right.up();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
}
