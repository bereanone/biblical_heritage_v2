import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/library/data/library_bible_book_aliases.dart';
import 'package:studybible2/features/library/data/library_citation_parser.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_controller.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_kokoro_adapters.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_models.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_ports.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_session.dart';
import 'package:studybible2/features/reader/presentation/tag_playback/tag_qwen_audio_cache.dart';

import 'package:studybible2/features/reader/presentation/tag_playback/tag_playback_planner.dart';

typedef PromiseVerse = ({String book, int chapter, int verse});

/// Reject ambiguous or partly parsed references instead of reading a wrong verse.
List<PromiseVerse> parsePromiseReference(String reference) {
  final matches = findLibraryCitations(reference);
  final verses = <PromiseVerse>[];
  var end = 0;
  for (final match in matches) {
    if (reference
        .substring(end, match.start)
        .replaceAll(RegExp(r'[\s;,]'), '')
        .isNotEmpty) {
      throw const FormatException(
        'This reference needs review before audio is available.',
      );
    }
    final book = expandedLibraryBibleBook(match.book);
    for (final part in match.locator.split(';')) {
      final pieces = part.trim().split(':');
      if (pieces.length != 2) {
        throw const FormatException(
          'This reference needs a chapter and verse.',
        );
      }
      final chapter = int.parse(pieces[0].trim());
      for (final group in pieces[1].split(',')) {
        final range = group.trim().split(RegExp(r'[-–—]'));
        final first = int.parse(range.first.trim());
        final last = int.parse(range.last.trim());
        if (chapter < 1 || first < 1 || last < first || last - first > 176) {
          throw const FormatException('This verse range needs review.');
        }
        for (var verse = first; verse <= last; verse++) {
          verses.add((book: book, chapter: chapter, verse: verse));
        }
      }
    }
    end = match.end;
  }
  if (verses.isEmpty ||
      reference.substring(end).replaceAll(RegExp(r'[\s.;]'), '').isNotEmpty) {
    throw const FormatException(
      'This reference needs review before audio is available.',
    );
  }
  return verses.toSet().toList();
}

Future<int> promisePassageBlock(String reference) async {
  final ref = parsePromiseReference(reference).first;
  final db = StudyBibleDatabase.instance;
  final books = await db.loadBooks();
  for (final book in books) {
    if (expandedLibraryBibleBook(book.bookName).toLowerCase() !=
        ref.book.toLowerCase()) {
      continue;
    }
    final block = await db.loadBlockIdForVerse(
      bookNumber: book.bookNumber,
      chapter: ref.chapter,
      verse: ref.verse,
    );
    if (block != null) return block;
  }
  throw const FormatException('This Bible reference could not be opened.');
}

class PromiseAudio {
  const PromiseAudio(this.session, this.passage);
  final TagPlaybackSession session;
  final String passage;
}

Future<PromiseAudio> openPromiseAudio(String reference) async {
  final refs = parsePromiseReference(reference);
  final db = StudyBibleDatabase.instance;
  final books = await db.loadBooks();
  final items = <TagPlaybackItem>[];
  final lines = <String>[];
  for (final ref in refs) {
    final matching = books.where(
      (book) =>
          expandedLibraryBibleBook(book.bookName).toLowerCase() ==
          ref.book.toLowerCase(),
    );
    if (matching.isEmpty) {
      throw const FormatException(
        'This Bible book needs review before audio is available.',
      );
    }
    final book = matching.first;
    final block = await db.loadBlockIdForVerse(
      bookNumber: book.bookNumber,
      chapter: ref.chapter,
      verse: ref.verse,
    );
    final text = await db.loadVerseText(
      bookNumber: book.bookNumber,
      chapter: ref.chapter,
      verse: ref.verse,
    );
    if (block == null || text == null || text.isEmpty) {
      throw const FormatException(
        'This verse could not be found in the Bible.',
      );
    }
    final label = '${book.bookName} ${ref.chapter}:${ref.verse}';
    lines.add('$label\n$text');
    items.add(
      TagPlaybackItem(
        entryId: block,
        label: label,
        preview: text,
        contentClips: [
          promiseSpeechClip(
            text: text,
            blockId: block,
            bookName: book.bookName,
            chapter: ref.chapter,
            verse: ref.verse,
          ),
        ],
      ),
    );
  }
  final session = TagPlaybackSession(
    tag: reference,
    controller: TagPlaybackController(
      items: items,
      renderer: _PromiseRecordingRenderer(),
      player: AudioplayersTagClipPlayer(speed: 1),
      includeNotes: false,
      speakReference: true,
      maxConcurrentRenders: 1,
    ),
  );
  return PromiseAudio(session, lines.join('\n\n'));
}

TagSpeechClip promiseSpeechClip({
  required String text,
  required int blockId,
  required String bookName,
  required int chapter,
  required int verse,
}) => TagSpeechClip(
  text: text,
  kind: TagClipKind.verse,
  blockId: blockId,
  reference: spokenBibleReference(
    bookName: bookName,
    chapter: chapter,
    verseStart: verse,
    verseEnd: verse,
  ),
);

/// Reuse verified recordings only; opening Promises never synthesizes Scripture.
class _PromiseRecordingRenderer implements TagClipRenderer {
  @override
  Future<String> render(TagSpeechClip clip) async {
    final path = await TagQwenAudioCache.instance.renderIfAvailable(
      clip,
      referenceAfterVerse: true,
    );
    if (path == null) {
      throw StateError('The saved recording for this verse is unavailable.');
    }
    return path;
  }

  @override
  Future<void> discard(String path) async {} // Shared audio cache owns the file.
}
