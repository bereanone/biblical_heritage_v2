import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/library_document_models.dart';
import 'package:studybible2/features/library/data/library_document_repository.dart';
import 'package:studybible2/features/library/data/library_navigation_companion.dart';
import 'package:studybible2/features/library/presentation/canonical_contents_dialog.dart';

LibraryCanonicalNavigationDestination node(
  String id,
  String label,
  int order, {
  String? parent,
  bool sequence = true,
}) => LibraryCanonicalNavigationDestination(
  id: id,
  parentId: parent,
  label: label,
  depth: parent == null ? 0 : 1,
  inReadingSequence: sequence,
  block: LibraryDocumentBlock(
    id: 'block-$order',
    libraryItemId: 'item',
    sectionId: 'section',
    displayOrder: order,
    blockType: LibraryDocumentBlockType.heading,
    plainText: label,
    formattedContent: LibraryFormattedContent.plain(label).toJson(),
    contentHash: 'hash',
  ),
);

void main() {
  test(
    'review companion is source pinned and preserves nested source order',
    () {
      final nodes = libraryNavigationCompanion(
        '149b46b345719eb5678339eacd9fa4b1f747358c7e8f7973b19b20a7683f9140',
      );
      expect(nodes.where((n) => n.isChapter).length, 73);
      expect(nodes.where((n) => n.parentId == 'sections').length, 8);
      expect(nodes.where((n) => n.parentId == 'full-page').length, 38);
      expect(nodes.where((n) => n.parentId == 'small').length, 108);
      expect(nodes.singleWhere((n) => n.id == 'chap01').parentId, 'section-1');
      expect(
        nodes.singleWhere((n) => n.id == 'intro-page-21').anchor,
        'Page_21',
      );
      expect(libraryNavigationCompanion('unrecognized'), isEmpty);
      expect(libraryNavigationCompanion(null), isEmpty);
    },
  );
  test(
    'reading sequence stays ordered without illustration detours or duplicate group targets',
    () {
      final entries = [
        node('group', 'Chapters', 20),
        node('first', 'First', 20, parent: 'group'),
        node('second', 'Second', 90, parent: 'group'),
        node('illustration', 'Earlier image', 10, sequence: false),
      ];
      expect(canonicalReadingSequence(entries).map((e) => e.id), [
        'first',
        'second',
      ]);
      expect(entries.map((e) => e.id), [
        'group',
        'first',
        'second',
        'illustration',
      ]);
    },
  );
  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets('nested menu expands and selects exact targets on $platform', (
      tester,
    ) async {
      tester.view.physicalSize = platform == TargetPlatform.macOS
          ? const Size(1200, 900)
          : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      LibraryCanonicalNavigationDestination? selected;
      final entries = [
        node('root', 'Sections and chapters', 20),
        node('section', '1. In the Beginning', 20, parent: 'root'),
        node('chapter', '1. Why Was Sin Permitted?', 21, parent: 'section'),
        node('images', 'Illustrations', 10),
        node('small', 'Small illustrations', 11, parent: 'images'),
        node(
          'bird',
          'Singing Birds · p. 51',
          100,
          parent: 'small',
          sequence: false,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: CanonicalContentsDialog(
              entries: entries,
              currentId: 'chapter',
              onSelected: (entry) => selected = entry,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('1. Why Was Sin Permitted?').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Singing Birds · p. 51').hitTestable(), findsNothing);
      await tester.tap(find.text('1. Why Was Sin Permitted?'));
      await tester.pump();
      expect(selected?.id, 'chapter');
      await tester.tap(find.text('Sections and chapters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Illustrations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Small illustrations'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Singing Birds · p. 51'));
      await tester.tap(find.text('Singing Birds · p. 51'));
      await tester.pump();
      expect(selected?.block.displayOrder, 100);
      expect(tester.takeException(), isNull);
    });
  }
}
