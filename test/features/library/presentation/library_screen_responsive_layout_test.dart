import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studybible2/core/bootstrap/publisher_content.dart';
import 'package:studybible2/features/library/presentation/library_screen.dart';
import 'package:studybible2/features/library/presentation/set_up_my_library_screen.dart';
import 'package:studybible2/features/utilities/data/pioneer_captured_html_import_folder_service.dart';

// These widget checks exercise the toolbar without a catalog database.
const _kTallDesktop = Size(1200, 1000);
const _kShortDesktop = Size(1200, 500);
const _kIphone = Size(390, 844);
const _kIpad = Size(768, 1024);
const _kAndroidPhone = Size(412, 915);
const _kAndroidTablet = Size(800, 1280);

PioneerCapturedHtmlAvailableImportReport _emptyImportReport() {
  return PioneerCapturedHtmlAvailableImportReport(
    rootPath: '/tmp/capture',
    imports: const [],
    completedAt: DateTime.utc(2026, 1, 1),
    message: 'No CaptureClipper imports are currently available.',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    final binding = TestWidgetsFlutterBinding.instance;
    binding.platformDispatcher.views.first.resetPhysicalSize();
    binding.platformDispatcher.views.first.resetDevicePixelRatio();
  });

  Future<void> pumpLibrary(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryScreen(initialCapturedImportReport: _emptyImportReport()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final toolbar = find.byKey(const ValueKey('library-catalog-toolbar'));
  final standardLayoutFinder = find.byKey(
    const ValueKey('library-standard-layout'),
  );

  testWidgets(
    'Top Shelf removes repeated headings and wraps only when needed',
    (tester) async {
      await pumpLibrary(tester, const Size(1090, 694));
      expect(find.text('eLibrary'), findsOne);
      expect(find.text('Library'), findsNothing);
      expect(find.text('Top Shelf'), findsOne);
      expect(find.text('All Books'), findsOne);
      expect(find.text('Recent'), findsOne);
      expect(find.text('Shelf'), findsOne);
      expect(find.byTooltip('Cover size'), findsOne);
      expect(find.text('Search Text'), findsOne);
      expect(tester.getSize(toolbar).height, lessThanOrEqualTo(108));
      // Test fonts take more horizontal space than the installed fonts.
      tester.view.physicalSize = const Size(1500, 694);
      await tester.pumpAndSettle();
      expect(tester.getSize(toolbar).height, lessThanOrEqualTo(56));
      expect(standardLayoutFinder, findsOne);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('core Download Books opens the setup screen with Top Shelf', (
    tester,
  ) async {
    final publisher = PublisherContent.instance;
    final previousCoreOnly = publisher.coreOnly;
    publisher.coreOnly = true;
    addTearDown(() => publisher.coreOnly = previousCoreOnly);

    await pumpLibrary(tester, _kAndroidPhone);
    await tester.tap(find.byTooltip('Library actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download Books'));
    await tester.pumpAndSettle();

    expect(find.byType(SetUpMyLibraryScreen), findsOneWidget);
    expect(find.text('Get Top Shelf'), findsOneWidget);
    expect(find.text('Download Ellen White Library'), findsOneWidget);
    expect(find.text('Pioneer Library'), findsOneWidget);

    await tester.tap(find.text('Get Top Shelf'));
    await tester.pumpAndSettle();
    expect(
      find.text('The complete Top Shelf download is being prepared.'),
      findsOneWidget,
    );
    expect(find.text('Get'), findsNothing);
  });

  testWidgets('All Books exposes collection and file filters', (tester) async {
    await pumpLibrary(tester, _kIphone);
    expect(find.byTooltip('Choose file type'), findsNothing);
    await tester.tap(find.text('All Books'));
    await tester.pumpAndSettle();
    expect(find.text('All Collections'), findsOne);
    expect(find.byTooltip('Choose file type'), findsOne);
    expect(find.text('Top Shelf'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('9. Shelf and List toggle without throwing', (tester) async {
    await pumpLibrary(tester, _kTallDesktop);

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cover size'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cover size'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '10. returning from a pushed route (as the reader does) leaves the '
    'sticky toolbar and tab/view controls usable',
    (tester) async {
      await pumpLibrary(tester, _kIphone);
      expect(toolbar, findsOne);

      // LibraryBookReaderScreen is opened via a plain route push (see
      // _openBookReader), so LibraryScreen's State survives for as long as
      // the pushed route is on top. Exercise that same push/pop mechanism
      // directly rather than the full reader stack, which needs real DB
      // items and is out of scope for this layout fix.
      final navigator = Navigator.of(
        tester.element(find.byType(LibraryScreen)),
      );
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Reader stand-in')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reader stand-in'), findsOne);

      navigator.pop();
      await tester.pumpAndSettle();

      expect(toolbar, findsOne);
      expect(find.text('All Books'), findsOne);
      expect(find.text('Shelf'), findsOne);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('resizing tall to short to tall keeps the toolbar usable', (
    tester,
  ) async {
    await pumpLibrary(tester, _kTallDesktop);
    expect(toolbar, findsOne);

    tester.view.physicalSize = _kShortDesktop;
    await tester.pumpAndSettle();
    expect(toolbar, findsOne);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = _kTallDesktop;
    await tester.pumpAndSettle();
    expect(toolbar, findsOne);
    expect(find.text('All Books'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('13. phone, tablet, and desktop window sizes all render a usable '
      'layout without overflow or exceptions', (tester) async {
    for (final size in [
      _kIphone,
      _kIpad,
      _kAndroidPhone,
      _kAndroidTablet,
      _kTallDesktop,
    ]) {
      await pumpLibrary(tester, size);
      expect(find.text('All Books'), findsOne, reason: 'at size $size');
      expect(find.text('Top Shelf'), findsOne);
      expect(find.text('Shelf'), findsOne, reason: 'at size $size');
      expect(find.text('List'), findsOne, reason: 'at size $size');
      expect(find.byTooltip('Journal').hitTestable(), findsOne);
      expect(tester.takeException(), isNull, reason: 'at size $size');
    }
  });
}
