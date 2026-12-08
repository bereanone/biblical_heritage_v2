import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_tag_list.dart';
import 'package:studybible2/features/journal/data/journal_tag_list_sender.dart';
import 'package:studybible2/features/reader/presentation/tag_quick_apply_helper.dart';

HashTagEntry _entry(int id, int order, {bool normalized = false}) =>
    HashTagEntry(
      id: id,
      bookNumber: 0,
      chapter: 0,
      verse: 0,
      verseEnd: 0,
      verseRef: 'note:$id',
      verseText: '',
      createdAt: id,
      sortOrder: order,
      isNormalized: normalized,
    );

/// A list store that records what the sender does.
class _FakeTags implements HashTagRepository {
  _FakeTags(Map<String, List<HashTagEntry>> lists) : lists = lists;
  final Map<String, List<HashTagEntry>> lists;
  final log = <String>[];
  var nextId = 100;
  bool failNotes = false;

  @override
  String normalizeTagName(String input) {
    final clean = input
        .trim()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceFirst(RegExp(r'^[#\$@]+'), '');
    return clean.isEmpty ? '' : '#$clean';
  }

  @override
  Future<List<HashTagEntry>> loadEntries(
    String tag, {
    String? category,
    HashTagEntrySortMode sortMode = HashTagEntrySortMode.slideOrder,
  }) async => List.of(lists[tag] ?? const []);

  @override
  Future<HashTagImportResult?> importSharedListFromText(
    String text, {
    String? targetCategory,
    SharedListImportMode mode = SharedListImportMode.separate,
  }) async {
    final lines = text.split('\n');
    final tag = lines.first;
    log.add('import $tag ${lines.skip(2).join('/')}');
    lists[tag] = [_entry(nextId++, 1)];
    return HashTagImportResult(
      tag: tag,
      parsedCount: 1,
      insertedCount: 1,
      updatedExistingCount: 0,
      skippedExistingCount: 0,
      failedCount: 0,
      failures: const [],
    );
  }

  @override
  Future<int> insertNoteItem({
    required String tag,
    required String noteText,
    String? referenceCode,
    String? category,
    String? noteFormatJson,
    bool allowBlank = false,
    HashTagEntry? after,
  }) async {
    if (failNotes) throw StateError('disk full');
    final id = nextId++;
    final title = noteFormatJson == null
        ? ''
        : RegExp(r'"user_title":"([^"]*)"').firstMatch(noteFormatJson)![1];
    log.add('note $id $tag [$title] $noteText');
    return id;
  }

  @override
  Future<void> updateEntry({
    required int id,
    required Map<String, Object?> values,
    bool normalized = false,
  }) async {
    final fields = values.entries.map((e) => '${e.key}=${e.value}').join(' ');
    log.add('update $id${normalized ? 'n' : ''} $fields');
  }

  @override
  Future<void> deleteEntry(int id, {bool normalized = false}) async =>
      log.add('trash $id${normalized ? 'n' : ''}');

  @override
  Future<void> hardDeleteInsertedEntryForRollback(int id) async =>
      log.add('rollback $id');

  @override
  Future<bool> saveTagCategory(
    String tag,
    String category, {
    String? currentCategory,
    bool currentCategoryKnown = false,
  }) async {
    log.add('forget $tag');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A list as the #tag screen hands it to the Journal, then fingerprinted
/// as the Journal does on arrival.
String _arrived() => journalReadTagList(
  '<p data-tag-list="#grace">#grace</p><p></p>'
  '<p data-tag-entry="1:0">But God commendeth.</p><p>— Romans 5:8</p><p></p>'
  '<p data-tag-entry="2:1">#grace Note 1</p><p>Free gift.</p><p></p>'
  '<p data-tag-entry="3:0">For by grace.</p><p>— Ephesians 2:8</p>'
  '<p>Note: Faith is the hand.</p>',
).stamped();

void main() {
  test('a list from a #tag screen keeps its name and entries', () {
    final list = journalReadTagList(_arrived());
    expect(list.name, '#grace');
    expect(list.returning, isTrue);
    expect(list.entries.map((e) => e.title), [
      'But God commendeth.',
      '#grace Note 1',
      'For by grace.',
    ]);
    expect(list.entries.map((e) => e.isScripture), [true, false, true]);
    expect(list.entries.every((e) => e.unchanged), isTrue);
    expect(list.entries[1].source, (id: 2, normalized: true));
  });

  test('a verse sent back goes to the tag reader reference first', () {
    final list = journalReadTagList(_arrived());
    expect(list.entries[2].scriptureLines, [
      'Ephesians 2:8',
      'For by grace.',
      'Note: Faith is the hand.',
    ]);
    // A reference written first by hand is left where it is.
    expect(
      journalReadTagList(
        '<p>John 3:16</p><p>For God so loved.</p>',
      ).entries.single.scriptureLines,
      ['John 3:16', 'For God so loved.'],
    );
    // A dash line that is not a Bible reference does not make a verse.
    expect(
      journalReadTagList(
        '<p>A thought</p><p>— a friend</p>',
      ).entries.single.isScripture,
      isFalse,
    );
  });

  test('an edited entry is no longer unchanged; others still are', () {
    final edited = _arrived().replaceFirst('Free gift.', 'Free gift of God.');
    final list = journalReadTagList(edited);
    expect(list.entries.map((e) => e.unchanged), [true, false, true]);
  });

  test('Return inside an entry keeps it one entry', () {
    final list = journalReadTagList(
      _arrived().replaceFirst(
        '<p>Free gift.</p>',
        '<p>Free gift.</p><p></p><p>Second paragraph.</p>',
      ),
    );
    expect(list.entries, hasLength(3));
    expect(list.entries[1].lines.last, 'Second paragraph.');
  });

  test('a page written by hand splits at blank lines and headings', () {
    final list = journalReadTagList(
      '<p>#hope (2 items)</p><p></p><h2>Anchor</h2><p>Sure and steadfast.</p>'
      '<h2>Romans 15:13</h2><p>Abound in hope.</p><p></p><p>Last thought</p>',
    );
    expect(list.name, '#hope');
    expect(list.returning, isFalse);
    expect(list.entries.map((e) => e.title), [
      'Anchor',
      'Romans 15:13',
      'Last thought',
    ]);
    expect(list.entries[1].isScripture, isTrue);
  });

  test('entries over the limits are named', () {
    final list = journalReadTagList(
      '<p>Short</p><p></p><p>Long one</p><p>${'x' * 4100}</p>',
    );
    final problems = list.problems();
    expect(problems.single, startsWith('Entry 2 (“Long one”) has 4,'));
    expect(problems.single, contains('holds up to 4,000'));
  });

  test('a new list gets its own name, with Bible and note entries', () async {
    final tags = _FakeTags({});
    final list = journalReadTagList(
      '<h2>Anchor</h2><p>Sure and steadfast.</p><p></p>'
      '<p>Romans 15:13</p><p>Abound in hope.</p>',
    );
    final sent = await journalSendTagList(
      repository: tags,
      draft: list,
      name: 'Hope',
      mode: JournalTagListMode.newList,
      mediaRoot: '/unused',
    );
    expect(sent.tag, '#Hope');
    expect(sent.added, 2);
    expect(
      tags.log.where((line) => line.startsWith('note')).single,
      contains('[Anchor] Sure and steadfast.'),
    );
    expect(tags.log, contains(contains('import #journalsend')));
    expect(tags.log.where((line) => line.startsWith('update')).toList(), [
      matches(r'^update \d+ tag=#Hope category=null sort_order=1$'),
      matches(r'^update \d+ tag=#Hope category=null sort_order=2$'),
    ]);
    expect(tags.log.last, startsWith('forget #journalsend'));
  });

  test(
    'a returning list keeps unchanged entries and trashes the rest',
    () async {
      final tags = _FakeTags({
        '#grace': [
          _entry(1, 1),
          _entry(2, 2, normalized: true),
          _entry(3, 3),
          _entry(4, 4),
        ],
      });
      final page = _arrived().replaceFirst('Free gift.', 'Free gift of God.');
      final sent = await journalSendTagList(
        repository: tags,
        draft: journalReadTagList(page),
        name: '#grace',
        mode: JournalTagListMode.update,
        category: 'Studies',
        mediaRoot: '/unused',
      );
      expect((sent.kept, sent.added, sent.removed), (2, 1, 2));
      // The edited note and the entry deleted on the page go to the Trash.
      expect(tags.log, containsAll(['trash 2n', 'trash 4']));
      expect(tags.log.where((line) => line.startsWith('update')).toList(), [
        'update 1 sort_order=1',
        matches(r'^update \d+ tag=#grace category=Studies sort_order=2$'),
        'update 3 sort_order=3',
      ]);
    },
  );

  test('adding to a list puts the entries after its last one', () async {
    final tags = _FakeTags({
      '#grace': [_entry(1, 1), _entry(2, 7)],
    });
    await journalSendTagList(
      repository: tags,
      draft: journalReadTagList('<p>New thought</p>'),
      name: '#grace',
      mode: JournalTagListMode.append,
      mediaRoot: '/unused',
    );
    expect(tags.log.last, matches(r'sort_order=8$'));
    expect(tags.log, isNot(contains(startsWith('trash'))));
  });

  test(
    'a failure removes what was added and leaves the list as it was',
    () async {
      final tags = _FakeTags({
        '#grace': [_entry(1, 1)],
      })..failNotes = true;
      await expectLater(
        journalSendTagList(
          repository: tags,
          draft: journalReadTagList(
            '<p>Romans 5:8</p><p>Text</p><p></p><p>A note</p>',
          ),
          name: '#grace',
          mode: JournalTagListMode.update,
          mediaRoot: '/unused',
        ),
        throwsStateError,
      );
      expect(
        tags.log.where((line) => line.startsWith('rollback')),
        hasLength(1),
      );
      expect(tags.log, isNot(contains(startsWith('trash'))));
      expect(tags.log, isNot(contains(startsWith('update'))));
    },
  );
}
