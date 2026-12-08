import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/library/data/library_catalog_service.dart';
import 'package:studybible2/features/library/data/library_reader_cover_profile.dart';
import 'package:studybible2/features/library/presentation/canonical_contents_dialog.dart';

void main() {
  test(
    'accepted PP label changes preserve raw audio-binding metadata and identity',
    () {
      final item = LibraryCatalogItem.fromRow({
        'id': 'accepted',
        'title': 'Patriarchs and Prophets — Listening Review',
        'author': 'Ellen Gould Harmon White',
        'file_hash': ppListeningSourceHash,
      });
      expect(item.displayTitle, 'Patriarchs and Prophets');
      expect(item.displayAuthor, 'Ellen G. White');
      expect(item.title, 'Patriarchs and Prophets — Listening Review');
      expect(item.fileHash, ppListeningSourceHash);
      expect(item.id, 'accepted');
      final other = LibraryCatalogItem.fromRow({
        'id': 'other',
        'title': 'Patriarchs and Prophets — Alternate Edition',
        'file_hash': 'other',
      });
      expect(other.displayTitle, contains('Alternate Edition'));
    },
  );
  test(
    'new Steps cover applies to the verified work and leaves unrelated covers alone',
    () {
      final item = LibraryCatalogItem.fromRow({
        'file_hash': stepsToChristSourceHash,
        'cover_path': 'publisher.jpg',
      });
      expect(item.coverPath, 'assets/library_covers/SC.png');
      expect(
        libraryUsesOriginalStepsCover(
          sourceHash: 'other',
          workId: 'Other',
          fileName: 'other.epub',
        ),
        isFalse,
      );
      expect(
        libraryFullSizeCoverPath('assets/library_covers/thumbs/CIS.png'),
        'assets/library_covers/CIS.png',
      );
      expect(
        libraryFullSizeCoverPath('/saved/own-cover.png'),
        '/saved/own-cover.png',
      );
      expect(libraryFullSizeCoverPath(null), isNull);
    },
  );
  test(
    'shelf replacement preserves other books and requires user-selected accepted edition',
    () {
      const old = 'library_item_research_epubs_egw_egw_books_en_pp_epub';
      expect(libraryPreferredPpShelf(['before', old, 'after', 'new'], 'new'), [
        'before',
        'new',
        'after',
      ]);
      expect(libraryPreferredPpShelf(['before', old, 'after'], 'new'), [
        'before',
        old,
        'after',
      ]);
      expect(libraryPreferredPpShelf(['before', 'new', 'after'], 'new'), [
        'before',
        'new',
        'after',
      ]);
    },
  );
  testWidgets(
    'Cover is the first contents item without changing source destinations',
    (tester) async {
      var selected = false;
      await tester.pumpWidget(
        MaterialApp(
          home: CanonicalContentsDialog(
            entries: const [],
            currentId: null,
            onSelected: (_) {},
            onCoverSelected: () => selected = true,
          ),
        ),
      );
      await tester.tap(find.text('Cover'));
      expect(selected, isTrue);
    },
  );
  test(
    'original replacement artwork is available as a bundled full-resolution cover',
    () {
      expect(
        File('assets/library_covers/SC.png').lengthSync(),
        greaterThan(500000),
      );
    },
  );
}
