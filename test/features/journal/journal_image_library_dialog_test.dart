import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:studybible2/features/journal/data/journal_image.dart';
import 'package:studybible2/features/journal/data/journal_image_library.dart';
import 'package:studybible2/features/journal/presentation/journal_image_library_dialog.dart';

class _Library extends JournalImageLibrary {
  final png = image.encodePng(image.Image(width: 8, height: 12));
  late final seed = JournalLibraryImage(
    id: 'seed',
    title: 'The image in Daniel 2',
    scripture: 'Daniel 2:31–33',
    tags: 'prophecy, kingdoms',
    source: 'Original AI-generated illustration',
    thumbnail: png,
    asset: 'seed.png',
  );
  late final mine = JournalLibraryImage(
    id: 'mine',
    title: 'My map',
    thumbnail: png,
  );
  bool failInsert = false;
  @override
  Future<List<JournalLibraryImage>> included() async => [seed];
  @override
  Future<List<JournalLibraryImage>> personal() async => [mine];
  @override
  Future<Uint8List> bytes(JournalLibraryImage item) async => png;
  @override
  Future<Map<String, Object>> insertion(
    JournalLibraryImage item, {
    bool caption = true,
  }) async {
    if (failInsert) throw StateError('Insert failed');
    return {
      ...prepareJournalImage(png),
      'alt': item.title,
      if (caption) 'caption': item.scripture,
    };
  }
}

void main() {
  for (final size in [const Size(390, 844), const Size(1100, 800)]) {
    testWidgets('browse, search, preview, and insert at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final library = _Library();
      Map<String, Object>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await showJournalImageLibrary(
                  context,
                  library: library,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text(library.seed.title), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pumpAndSettle();
      expect(find.text('No matching images.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'kingdoms Daniel');
      await tester.pumpAndSettle();
      expect(find.text(library.seed.title), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('My Images'));
      await tester.pumpAndSettle();
      expect(find.text('My map'), findsOneWidget);
      await tester.tap(find.text('Included Images'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(library.seed.title));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Original AI-generated illustration'), findsOneWidget);
      library.failInsert = true;
      await tester.tap(find.text('Insert into Journal'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not insert the image. Please try again.'),
        findsOneWidget,
      );
      expect(result, isNull);
      library.failInsert = false;
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert into Journal'));
      await tester.pumpAndSettle();
      expect(result!['alt'], library.seed.title);
      expect(result!.containsKey('caption'), isFalse);
      expect(find.text('Image Library'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
