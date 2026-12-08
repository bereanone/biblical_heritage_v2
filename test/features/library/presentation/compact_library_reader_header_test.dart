import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/presentation/compact_library_reader_header.dart';

void main() {
  testWidgets('iPhone header fits one row and keeps reader actions', (
    tester,
  ) async {
    final header = find.byType(CompactLibraryReaderHeader);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                expect(usesCompactLibraryReader(context), isTrue);
                return Align(
                  alignment: Alignment.topCenter,
                  child: CompactLibraryReaderHeader(
                    title: 'Bible Readings for the Home Circle (1914)',
                    backLabel: 'Back to Bible',
                    onBack: () {},
                    onSearch: () {},
                    onLibrary: () {},
                    journal: IconButton(
                      tooltip: 'Journal',
                      icon: const Icon(Icons.edit_note),
                      onPressed: () {},
                    ),
                    menu: TextButton(
                      onPressed: () {},
                      child: const Text('Menu'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(tester.getSize(header).height, lessThanOrEqualTo(56));
      expect(find.byTooltip('Library'), findsOneWidget);
      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.byTooltip('Journal'), findsOneWidget);
      expect(find.text('Menu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
