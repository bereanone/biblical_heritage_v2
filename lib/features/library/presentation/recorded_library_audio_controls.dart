import '../../reader/presentation/bible_loop_picker.dart' show BibleLoopControl;
import 'recorded_source_coordinates.dart';
import '../data/library_reader_cover_profile.dart';
import '../data/recorded_word_timings.dart';
import 'reading_speed_button.dart' show readingSpeedLabel;
import 'mac_reader_autoscroll_controller.dart' show normalizeSpeechRate;
import 'audio_timeline_migration.dart';
import 'watch_library_catalog.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../data/optional_book_companions.dart';
import '../data/wor_publisher_audio_correction.dart';
import '../data/lessons_bundled_audio.dart';
import '../data/lessons_reading_edition.dart';
import '../../../core/bootstrap/bundled_content_platform.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'library_speech_queue.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/audio/narration_media_session.dart';
import '../../../core/theme/app_settings_service.dart';

/// A Contents target can be a heading with no recorded cue. Find the first
/// recorded paragraph within that destination, never an earlier saved place.
Future<String?> recordedCursorForNavigation({
  required String cursor,
  required Future<LibrarySpeechItem?> Function(String) load,
  required Set<String> recordedCursors,
  String? endCursor,
}) async {
  final seen = <String>{};
  while (cursor != endCursor && seen.add(cursor) && seen.length <= 10000) {
    final item = await load(cursor);
    if (item == null || item.sourceCursor == endCursor) return null;
    if (recordedCursors.contains(item.sourceCursor)) return item.sourceCursor;
    cursor = item.nextCursor;
  }
  return null;
}

/// Titles and bylines immediately preceding the first recorded paragraph
/// belong to that chapter's opening, even when absent from cue metadata.
/// Stop at body text so an unrelated paragraph can never become an alias.
Iterable<LibrarySpeechItem> recordedChapterOpeningItems(
  List<LibrarySpeechItem> items,
  int firstCueItem,
) sync* {
  for (var i = firstCueItem - 1; i >= 0 && items[i].isHeading; i--) {
    yield items[i];
  }
}

bool recordedChapterOpening(int cueIndex, Duration position) =>
    cueIndex == 0 && position < const Duration(seconds: 3);

int previousRecordedChapterIndex(int currentIndex, Duration position) =>
    position >= const Duration(seconds: 3)
    ? currentIndex
    : (currentIndex - 1).clamp(0, currentIndex);

int recordedNextPlayableCueIndex(
  List<RecordedLibraryAudioCue> cues,
  int currentIndex, {
  required bool includeMarginNotes,
}) {
  var next = currentIndex + 1;
  if (!includeMarginNotes) {
    while (next < cues.length && cues[next].role == 'margin_note') {
      next++;
    }
  }
  return next;
}

/// Estimated progress when a recording supplies paragraph cues only.
/// The end is the next cue or the loaded track duration for its last paragraph.
int recordedParagraphFollowOffset({
  required Duration position,
  required Duration start,
  required Duration end,
  required int textLength,
}) {
  final span = (end - start).inMilliseconds;
  if (span <= 0 || textLength <= 1) return 0;
  final progress = ((position - start).inMilliseconds / span).clamp(0.0, 1.0);
  return ((textLength - 1) * progress).round();
}

@visibleForTesting
double recordedMarginNoteLineStartFraction(String text, int lineIndex) {
  final bodyStart =
      RegExp(
        r'^Margin notes\.\s*',
        caseSensitive: false,
      ).firstMatch(text)?.end ??
      0;
  final body = text.substring(bodyStart);
  final matches = RegExp(r'[^\r\n]+')
      .allMatches(body)
      .where((match) => match.group(0)!.trim().isNotEmpty)
      .toList(growable: false);
  if (matches.isEmpty) return 0;
  final index = lineIndex.clamp(0, matches.length - 1);
  return ((bodyStart + matches[index].start) / text.length).clamp(0.0, 1.0);
}

String _recordedCueWords(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'\[\d+\]'), '')
    .replaceAll('’', "'")
    .replaceAll(RegExp(r"[^a-z0-9']+"), ' ')
    .trim();

/// Short headings are real audio destinations too. Validate saved source
/// locations against their text, then fall back to forward source matching.
int recordedCueItemIndex(
  RecordedLibraryAudioCue cue,
  List<LibrarySpeechItem> items, {
  int startIndex = 0,
  String Function(LibrarySpeechItem)? normalizedText,
}) {
  final wordsFor = normalizedText ?? (item) => _recordedCueWords(item.text);
  if (cue.textDigest != null) {
    bool matches(LibrarySpeechItem item) =>
        sha256.convert(utf8.encode(wordsFor(item))).toString() ==
        cue.textDigest;
    if (cue.sourceCursor != null) {
      final direct = items.indexWhere(
        (item) => item.sourceCursor == cue.sourceCursor && matches(item),
        startIndex,
      );
      if (direct >= 0) return direct;
    }
    // A malformed metadata digest must not hide an otherwise exact source
    // match. Keep this recovery bound to both cursor and complete cue text.
    final cueWords = _recordedCueWords(cue.text);
    if (cue.sourceCursor != null &&
        cueWords.isNotEmpty &&
        sha256.convert(utf8.encode(cueWords)).toString() != cue.textDigest) {
      final exact = items.indexWhere(
        (item) =>
            item.sourceCursor == cue.sourceCursor && wordsFor(item) == cueWords,
        startIndex,
      );
      if (exact >= 0) return exact;
    }
    return items.indexWhere(matches, startIndex);
  }
  final wanted = _recordedCueWords(cue.text);
  if (wanted.isEmpty) return -1;
  // A separate margin-note recording belongs to its owning paragraph even
  // though its words differ from the paragraph's narration.
  if (cue.role == 'margin_note' && cue.sourceCursor != null) {
    return items.indexWhere((item) => item.sourceCursor == cue.sourceCursor);
  }
  if (cue.sourceCursor != null) {
    final direct = items.indexWhere(
      (item) =>
          item.sourceCursor == cue.sourceCursor && wordsFor(item) == wanted,
      startIndex,
    );
    if (direct >= 0) return direct;
  }
  final words = wanted.split(' ');
  if (words.length < 5) {
    return items.indexWhere((item) => wordsFor(item) == wanted, startIndex);
  }
  final prefix = words.take(12).join(' ');
  return items.indexWhere(
    (item) => wordsFor(item).contains(prefix),
    startIndex,
  );
}

class RecordedLibraryAudioTrack {
  const RecordedLibraryAudioTrack(
    this.chapter,
    this.title,
    this.file, {
    this.cues = const [],
  });
  final int chapter;
  final String title;
  final File file;
  final List<RecordedLibraryAudioCue> cues;

  String get chapterTitle =>
      title.trim().isEmpty ? 'Chapter $chapter' : title.trim();

  bool get opensWithChapterTitle {
    String normalize(String value) => value
        .toLowerCase()
        .replaceFirst(RegExp(r'^\s*chapter\s+\d+\s*[:.—–-]?\s*'), '')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final expected = normalize(chapterTitle);
    if (expected.isEmpty) return false;
    final first = cues.firstOrNull;
    if (first == null || first.start > const Duration(seconds: 2)) return false;
    return normalize(first.text) == expected ||
        first.openingSources.any((cue) => normalize(cue.text) == expected);
  }
}

class RecordedLibraryAudioCue {
  const RecordedLibraryAudioCue(
    this.start,
    this.text, {
    this.phrases = const [],
    this.textDigest,
    this.sourceCursor,
    this.sourceOffset,
    this.sourceEndOffset,
    this.role,
    this.noteOrder,
    this.openingSources = const [],
  });
  final List<RecordedLibraryAudioCue> openingSources;
  final String? role;
  final int? noteOrder;
  final String? sourceCursor;
  final int? sourceOffset;
  final int? sourceEndOffset;
  final Duration start;
  final String text;
  final String? textDigest;
  final List<RecordedLibraryAudioCue> phrases;
}

/// Exact source coordinates disambiguate repeated words. Never infer a seek
/// time from character percentage or silently restart at a different word.
Duration? recordedWordSeekPosition(RecordedLibraryAudioCue cue, int offset) {
  if (offset <= 0) return cue.start;
  final requested = offset;
  // Opening quotation marks belong to the same selected word.
  while (offset < cue.text.length && '“”"‘’('.contains(cue.text[offset])) {
    offset++;
  }
  RecordedLibraryAudioCue? previous;
  for (final word in cue.phrases) {
    final start = word.sourceOffset;
    final end = word.sourceEndOffset;
    if (start == null || end == null) continue;
    if (start <= offset && offset < end) {
      final ms = (cue.start + word.start).inMilliseconds - 80;
      return Duration(milliseconds: ms < 0 ? 0 : ms);
    }
    if (start <= requested &&
        (previous == null || start > previous.sourceOffset!))
      previous = word;
  }
  if (previous != null) {
    final ms = (cue.start + previous.start).inMilliseconds - 80;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }
  return null;
}

class RecordedLibraryAudioPackage {
  const RecordedLibraryAudioPackage(
    this.title,
    this.tracks, {
    this.totalChapters,
    this.timelineMigration,
    this.timelineTracks,
    this.timelineVersion,
  });
  final String title;
  final List<RecordedLibraryAudioTrack> tracks;
  final int? totalChapters;
  final Map<String, dynamic>? timelineMigration;
  final List<dynamic>? timelineTracks;
  final String? timelineVersion;
  Map<String, dynamic> remapSavedPosition(Map<String, dynamic> saved) =>
      remapLibraryAudioPosition(saved, timelineMigration, timelineTracks);
  bool get hasMarginNotes =>
      tracks.any((track) => track.cues.any((cue) => cue.role == 'margin_note'));
  bool get isComplete =>
      totalChapters != null &&
      tracks.length == totalChapters &&
      List.generate(
        tracks.length,
        (i) => tracks[i].chapter == i + 1,
      ).every((v) => v);
  static final _localPackages =
      <
        String,
        ({
          String stamp,
          List<String> recordings,
          RecordedLibraryAudioPackage package,
        })
      >{};

  static Future<List<String>> _recordingStamps(
    List<RecordedLibraryAudioTrack> tracks,
  ) => Future.wait(
    tracks.map((track) async {
      final stat = await track.file.stat();
      return stat.type == FileSystemEntityType.file && stat.size > 0
          ? '${stat.size}:${stat.modified.microsecondsSinceEpoch}:'
                '${stat.changed.microsecondsSinceEpoch}'
          : '';
    }),
  );

  static String normalize(String title) =>
      title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  static Future<RecordedLibraryAudioPackage?> find(
    String title, {
    String? sourceHash,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    return findIn(
      Directory('${docs.path}/elibrary_audio'),
      title,
      sourceHash: sourceHash,
    );
  }

  static Future<RecordedLibraryAudioPackage?> findIn(
    Directory root,
    String title, {
    String? sourceHash,
  }) async {
    if (!bundledContentEnabled) {
      await LessonsBundledAudio.ensure(root, sourceHash);
    }
    if (!await root.exists()) return null;
    if (!bundledContentEnabled) {
      await WorPublisherAudioCorrection.ensure(root, sourceHash);
    }
    final directories = (await root.list(followLinks: false).toList())
        .whereType<Directory>()
        .where(
          (d) => !d.uri.pathSegments
              .where((s) => s.isNotEmpty)
              .last
              .startsWith('.'),
        )
        .toList();
    final selected = <String>{};
    final pointer = File('${root.path}/bundled-current.json');
    if (await pointer.exists()) {
      try {
        final current = jsonDecode(await pointer.readAsString()) as Map;
        selected.addAll(current.values.whereType<String>());
      } catch (_) {
        /* Existing manually installed packages remain usable. */
      }
    }
    String folderName(Directory d) =>
        d.uri.pathSegments.where((s) => s.isNotEmpty).last;
    directories.removeWhere(
      (d) =>
          folderName(d).startsWith('bundled-') &&
          !selected.contains(folderName(d)),
    );
    directories.sort(
      (a, b) => (selected.contains(folderName(b)) ? 1 : 0).compareTo(
        selected.contains(folderName(a)) ? 1 : 0,
      ),
    );
    for (final entity in directories) {
      final manifest = File('${entity.path}/audio-manifest.json');
      if (!await manifest.exists()) continue;
      try {
        final stat = await manifest.stat();
        final stamp =
            '${stat.size}:${stat.modified.microsecondsSinceEpoch}:'
            '${stat.changed.microsecondsSinceEpoch}';
        final key = '${manifest.path}:$sourceHash:${normalize(title)}';
        final cached = _localPackages[key];
        if (cached != null && cached.stamp == stamp) {
          final recordings = await _recordingStamps(cached.package.tracks);
          if (List.generate(
            recordings.length,
            (i) => recordings[i] != '' && recordings[i] == cached.recordings[i],
          ).every((matches) => matches)) {
            return cached.package;
          }
        }
        final json =
            jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
        final requiredSource = json['requires_source_sha256'] as String?;
        if (libraryUsesSourceBoundStepsRecording(sourceHash) &&
            requiredSource != sourceHash) {
          continue;
        }
        if (sourceHash == LessonsReadingEdition.sourceHash &&
            normalize(title) == normalize('Lessons on Faith') &&
            requiredSource != sourceHash)
          continue;
        final isWor =
            normalize(json['title'] as String) ==
            normalize('Waggoner on Romans');
        // Even older manually copied WOR packages cannot attach by title alone.
        if (isWor && !OptionalBookCompanions.matchesWorAudio(sourceHash))
          continue;
        if (requiredSource != null && requiredSource != sourceHash) continue;
        if (!isWor && normalize(json['title'] as String) != normalize(title))
          continue;
        final tracks = <RecordedLibraryAudioTrack>[];
        for (final row in json['tracks'] as List) {
          final name = row['file'] as String;
          // Only files owned by this package are playable.
          final audioName = sourceHash == stepsToChristClearedSourceHash
              ? RegExp(r'^[A-Za-z0-9 _.-]+\.(mp3|wav)$')
              : RegExp(r'^[A-Za-z0-9 _.-]+\.mp3$');
          if (!audioName.hasMatch(name) || name.contains('..')) {
            continue;
          }
          final file = File('${entity.path}/$name');
          if (!await file.exists() || await file.length() == 0) continue;
          final timedRow = await RecordedWordTimings.bundled.apply(
            Map<String, dynamic>.from(row as Map),
            file,
          );
          tracks.add(
            RecordedLibraryAudioTrack(
              row['chapter'] as int,
              row['title'] as String,
              file,
              cues: [
                for (final cue in timedRow['cues'] as List? ?? const [])
                  RecordedLibraryAudioCue(
                    Duration(milliseconds: (cue['start_ms'] as num).round()),
                    cue['text'] as String? ?? '',
                    textDigest: cue['text_sha256'] as String?,
                    sourceCursor: cue['source_cursor']?.toString(),
                    role: cue['role']?.toString(),
                    noteOrder: (cue['note_order'] as num?)?.toInt(),
                    openingSources: [
                      for (final alias
                          in cue['opening_sources'] as List? ?? const [])
                        RecordedLibraryAudioCue(
                          Duration.zero,
                          alias['text'] as String? ?? '',
                          textDigest: alias['text_sha256'] as String?,
                          sourceCursor: alias['cursor']?.toString(),
                        ),
                    ],
                    phrases: [
                      for (final phrase in cue['phrases'] as List? ?? const [])
                        // Duplicate whole-paragraph markers have no phrase timing.
                        // Old LOF markers used absolute timestamps; reading those
                        // as relative delays following by another entire cue.
                        if (!(phrase['source_start_offset'] == null &&
                            (cue['phrases'] as List).length == 1 &&
                            _recordedCueWords(phrase['text'] as String) ==
                                _recordedCueWords(cue['text'] as String)))
                          RecordedLibraryAudioCue(
                            Duration(
                              milliseconds: (phrase['start_ms'] as num).round(),
                            ),
                            phrase['text'] as String,
                            sourceOffset:
                                (phrase['source_start_offset'] as num?)
                                    ?.toInt(),
                            sourceEndOffset:
                                (phrase['source_end_offset'] as num?)?.toInt(),
                          ),
                    ],
                  ),
              ],
            ),
          );
        }
        tracks.sort((a, b) => a.chapter.compareTo(b.chapter));
        if (tracks.isNotEmpty) {
          final package = RecordedLibraryAudioPackage(
            json['title'] as String,
            tracks,
            totalChapters: json['total_chapters'] as int?,
            timelineMigration:
                json['timeline_migration'] as Map<String, dynamic>?,
            timelineTracks: json['tracks'] as List<dynamic>?,
            timelineVersion: json['timeline_version'] as String?,
          );
          if (package.isComplete) {
            if (_localPackages.length >= 8) {
              _localPackages.remove(_localPackages.keys.first);
            }
            _localPackages[key] = (
              stamp: stamp,
              recordings: await _recordingStamps(tracks),
              package: package,
            );
          }
          return package;
        }
      } catch (_) {
        /* Ignore an incomplete transfer; synthesis remains available. */
      }
    }
    return null;
  }
}

class RecordedLibraryAudioControls extends StatefulWidget {
  const RecordedLibraryAudioControls({
    super.key,
    required this.package,
    required this.bookId,
    required this.beforePlay,
    required this.load,
    required this.reveal,
    required this.startCursor,
    required this.selectedCursor,
    this.readerCursor,
    this.playbackRate = 1,
    this.onPlaybackRateChanged,
    this.playbackEnabled = true,
    this.canPlay,
    this.announceChapterTitle,
    this.cancelChapterAnnouncement,
    this.editPronunciations,
  });
  final bool playbackEnabled;
  final bool Function()? canPlay;
  final double playbackRate;
  final ValueChanged<double>? onPlaybackRateChanged;
  final RecordedLibraryAudioPackage package;
  final String bookId;
  final Future<void> Function() beforePlay;
  final Future<void> Function(String, double)? announceChapterTitle;
  final Future<void> Function()? cancelChapterAnnouncement;
  final Future<void> Function()? editPronunciations;
  final Future<LibrarySpeechItem?> Function(String) load;
  final Future<void> Function(LibrarySpeechItem) reveal;
  final String startCursor;
  final String? Function() selectedCursor;
  final String Function()? readerCursor;
  @override
  State<RecordedLibraryAudioControls> createState() =>
      RecordedLibraryAudioControlsState();
}

class RecordedLibraryAudioControlsState
    extends State<RecordedLibraryAudioControls>
    with WidgetsBindingObserver {
  bool get _playbackAllowed =>
      widget.playbackEnabled && (widget.canPlay?.call() ?? true);

  final _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  NarrationMediaLease? _lease;
  int _index = 0;
  Duration _position = Duration.zero;
  Duration _trackDuration = Duration.zero;
  bool _playing = false;
  bool _watchOwnsPlayback = false;
  late double _readingRate;
  bool _busy = false;
  bool _preparing = true;
  String? _feedbackMessage;
  bool _loaded = false;
  final Map<String, LibrarySpeechItem> _cueItems = {};
  final Map<String, LibrarySpeechItem> _phraseItems = {};
  String? _lastCue;
  String? _lastRequestedCursor;
  String? _loop;
  String _lastLoop = 'chapter';
  Duration? _loopStart;
  Duration? _loopEnd;
  int? _loopCueIndex;
  bool _loopSeeking = false;
  bool _announcingChapter = false;
  int _repeatRevision = 0;

  Future<void> _showAudioSettings() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('eLibrary Audio Settings'),
                trailing: IconButton(
                  tooltip: 'Close audio settings',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(sheetContext),
                ),
              ),
              ListTile(
                title: const Text('Voice speed'),
                subtitle: Text('${_readingRate.toStringAsFixed(2)}×'),
                trailing: TextButton(
                  onPressed: _readingRate == 1
                      ? null
                      : () {
                          unawaited(_setReadingRate(1));
                          update(() {});
                        },
                  child: const Text('1.0× (Normal)'),
                ),
              ),
              Slider(
                value: _readingRate,
                min: 0.75,
                max: 1.5,
                divisions: 15,
                label: '${_readingRate.toStringAsFixed(2)}×',
                onChanged: (rate) {
                  unawaited(_setReadingRate(rate));
                  update(() {});
                },
              ),
              if (widget.editPronunciations != null)
                ListTile(
                  title: const Text('Pronunciations'),
                  subtitle: const Text(
                    'For spoken chapter titles. Recorded narration keeps its original voice.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(widget.editPronunciations!());
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
  bool _includeMarginNotes = true;
  bool _skippingMarginNote = false;

  Future<void> _setReadingRate(double rate) async {
    rate = normalizeSpeechRate(rate);
    setState(() => _readingRate = rate);
    widget.onPlaybackRateChanged?.call(rate);
    await _applyReadingRate();
    await _save();
    // Make the same preference available before a later Watch handoff.
    unawaited(WatchLibraryCatalog.refresh());
  }

  Future<void> _applyReadingRate() async {
    if (_watchOwnsPlayback) {
      await _watchCommand('rate:$_readingRate');
    } else if (!_announcingChapter) {
      await _player.setPlaybackRate(_readingRate);
    }
  }

  @override
  void didUpdateWidget(covariant RecordedLibraryAudioControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playbackEnabled && !widget.playbackEnabled) {
      unawaited(_pause());
    }
    final rate = normalizeSpeechRate(widget.playbackRate);
    if (widget.playbackRate != oldWidget.playbackRate && rate != _readingRate) {
      _readingRate = rate;
      unawaited(_applyReadingRate().then((_) => _save()));
    }
  }

  int _activeCueIndex(Duration position) {
    final cues = widget.package.tracks[_index].cues;
    var active = -1;
    for (var i = 0; i < cues.length; i++) {
      if (cues[i].start > position) break;
      active = i;
    }
    return active;
  }

  Future<void> _skipMarginNoteAt(Duration position) async {
    if (_includeMarginNotes || _skippingMarginNote) return;
    final cues = widget.package.tracks[_index].cues;
    final active = _activeCueIndex(position);
    if (active < 0 || cues[active].role != 'margin_note') return;
    _skippingMarginNote = true;
    try {
      final next = recordedNextPlayableCueIndex(
        cues,
        active,
        includeMarginNotes: false,
      );
      if (next < cues.length) {
        final target = cues[next].start;
        _lastCue = null;
        _position = target;
        if (_watchOwnsPlayback) {
          await _watchCommand(
            'seek',
            chapter: widget.package.tracks[_index].chapter,
            position: target,
            play: _playing,
          );
        } else {
          await _player.seek(target);
        }
        _follow(target);
      } else {
        await _next();
      }
    } finally {
      _skippingMarginNote = false;
    }
  }

  Future<void> _toggleMarginNotes() async {
    setState(() => _includeMarginNotes = !_includeMarginNotes);
    await _save();
    if (!_includeMarginNotes) await _skipMarginNoteAt(_position);
  }

  Future<void> _chooseLoop() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Loop off'),
              onTap: () => Navigator.pop(context, 'off'),
            ),
            ListTile(
              title: const Text('Loop book'),
              enabled: true,
              subtitle: Text(
                widget.package.isComplete
                    ? widget.package.title
                    : '${widget.package.tracks.length} downloaded chapters',
              ),
              onTap: () => Navigator.pop(context, 'book'),
            ),
            ListTile(
              title: const Text('Loop chapter'),
              subtitle: Text(widget.package.tracks[_index].title),
              onTap: () => Navigator.pop(context, 'chapter'),
            ),
            ListTile(
              title: const Text('Loop paragraph'),
              onTap: () => Navigator.pop(context, 'paragraph'),
            ),
          ],
        ),
      ),
    );
    if (mounted && choice != null) await _setLoop(choice);
  }

  Future<void> _toggleLoop() => _setLoop(_loop == null ? _lastLoop : 'off');

  Future<void> _setLoop(String choice, {int? paragraphCueIndex}) async {
    if (_watchOwnsPlayback) {
      await _watchCommand('loop:${choice == 'paragraph' ? 'verse' : choice}');
      return;
    }
    setState(() {
      _loop = choice == 'off' ? null : choice;
      _loopCueIndex = null;
      _loopStart = null;
      _loopEnd = null;
      if (_loop == 'paragraph') {
        final cues = widget.package.tracks[_index].cues;
        var i = 0;
        for (var j = 0; j < cues.length; j++) {
          if (cues[j].start <= _position) i = j;
        }
        if (cues.isNotEmpty) {
          if (!_cueItems.containsKey('$_index:$i') && i + 1 < cues.length) i++;
          i = paragraphCueIndex ?? i;
          _loopCueIndex = i;
          _loopStart = cues[i].start;
          _loopEnd = i + 1 < cues.length ? cues[i + 1].start : null;
        } else {
          _loop = null;
        }
      }
      if (_loop case final active?) _lastLoop = active;
    });
  }

  Future<bool> _watchCommand(
    String command, {
    int? chapter,
    Duration? position,
    bool? play,
  }) async {
    if ((command == 'start' || play == true) && !_playbackAllowed) return false;
    try {
      await WatchLibraryCatalog.command(
        widget.bookId,
        command,
        chapter: chapter,
        position: position,
        play: play,
      );
      if (mounted && _feedbackMessage != null)
        setState(() => _feedbackMessage = null);
      return true;
    } catch (error) {
      if (mounted)
        setState(
          () => _feedbackMessage = 'Recorded audio could not update: $error',
        );
      return false;
    }
  }

  void _watchPlaybackChanged() {
    if (!mounted) return;
    final state = WatchLibraryCatalog.playback.value;
    if (state == null ||
        !state.nativePlayback ||
        state.bookId != widget.bookId) {
      if (_watchOwnsPlayback) {
        setState(() {
          _watchOwnsPlayback = false;
          _playing = false;
        });
        _keepReaderAwake(false);
      }
      return;
    }
    if (!_playbackAllowed && state.playing) {
      _watchOwnsPlayback = true;
      unawaited(_watchCommand('pause'));
      return;
    }
    final index = widget.package.tracks.indexWhere(
      (t) => t.chapter == state.chapter,
    );
    if (index < 0) return;
    final starting = state.playing && (!_watchOwnsPlayback || !_playing);
    setState(() {
      _watchOwnsPlayback = true;
      _index = index;
      _position = state.position;
      _readingRate = state.readingRate;
      if (state.duration > Duration.zero) _trackDuration = state.duration;
      _playing = state.playing;
      _loop = state.readerLoop;
      if (_loop case final active?) _lastLoop = active;
      _loopCueIndex = state.paragraph - 1;
      _feedbackMessage = null;
      _loaded = false;
    });
    if (widget.playbackRate != _readingRate) {
      widget.onPlaybackRateChanged?.call(_readingRate);
    }
    if (starting) unawaited(widget.beforePlay());
    _keepReaderAwake(_playing);
    // A local position-only selection must not scroll to the chapter opening.
    if (!_changingSource) _follow(_position);
  }

  Future<void> _repeatAt(Duration start, {bool announceChapter = false}) async {
    if (_loopSeeking || !_playbackAllowed) return;
    _loopSeeking = true;
    final revision = _repeatRevision;
    bool stillRepeating() =>
        mounted &&
        revision == _repeatRevision &&
        _playbackAllowed &&
        !_watchOwnsPlayback;
    try {
      final track = widget.package.tracks[_index];
      final announce = widget.announceChapterTitle;
      if (announceChapter && announce != null && !track.opensWithChapterTitle) {
        setState(() {
          _announcingChapter = true;
          _playing = true;
          _position = start;
        });
        _publish();
        try {
          await announce(track.chapterTitle, _readingRate);
        } catch (error) {
          debugPrint('Chapter title could not play: $error');
        }
        if (!stillRepeating()) return;
        _announcingChapter = false;
      }
      await _player.seek(start);
      if (!stillRepeating()) return;
      _lastCue = null;
      _follow(start);
      await _player.setPlaybackRate(_readingRate);
      if (!stillRepeating()) return;
      await NarrationMediaSession.instance.activateAudioSession(
        'library repeat',
      );
      if (!stillRepeating()) return;
      await _player.resume();
    } finally {
      _loopSeeking = false;
    }
  }

  Future<void>? _navigationReady;
  int _navigationRevision = 0;
  bool _navigationUnavailable = false;
  bool _chapterStartPending = false;
  bool _changingSource = false;

  Future<void> selectForPlayback(
    String cursor, {
    String? endCursor,
    bool exact = false,
  }) {
    if (_playing) setState(() => _playing = false);
    return _queueNavigation(
      (revision) =>
          _selectForPlayback(cursor, endCursor, revision, exact: exact),
    );
  }

  Future<void> _queueNavigation(Future<void> Function(int) navigate) {
    final revision = ++_navigationRevision;
    final previous = _navigationReady;
    return _navigationReady = () async {
      await previous;
      if (mounted && revision == _navigationRevision) await navigate(revision);
    }();
  }

  Future<void> _selectForPlayback(
    String cursor,
    String? endCursor,
    int revision, {
    required bool exact,
  }) async {
    await _ready;
    if (!mounted || revision != _navigationRevision) return;
    await _pause();
    final target = exact
        ? cursor
        : await recordedCursorForNavigation(
            cursor: cursor,
            load: widget.load,
            recordedCursors: _cueItems.values
                .map((item) => item.sourceCursor)
                .toSet(),
            endCursor: endCursor,
          );
    if (!mounted || revision != _navigationRevision) return;
    _chapterStartPending = false;
    _feedbackMessage = null;
    final positioned =
        target != null &&
        await _seekSelected(
          requestedCursor: target,
          force: true,
          preserveLoop: exact,
        );
    if (!mounted || revision != _navigationRevision) return;
    setState(() => _navigationUnavailable = !positioned);
    if (positioned) {
      // Normal Play should honor this destination even if a mounted reader
      // still exposes its earlier selection while rebuilding.
      _lastRequestedCursor = widget.selectedCursor();
      await _save();
      _publish();
    }
  }

  Future<void> playFromParagraph(String cursor, {int startOffset = 0}) =>
      _queueNavigation(
        (revision) => _playFromParagraph(cursor, startOffset, revision),
      );

  Future<void> _playFromParagraph(
    String cursor,
    int startOffset,
    int revision,
  ) async {
    await _ready;
    if (!mounted || revision != _navigationRevision) return;
    await _pause();
    if (!mounted || revision != _navigationRevision) return;
    _chapterStartPending = false;
    _feedbackMessage = null;
    final positioned = await _seekSelected(
      requestedCursor: cursor,
      sourceOffset: startOffset,
      force: true,
      preserveLoop: true,
    );
    if (!mounted || revision != _navigationRevision) return;
    setState(() => _navigationUnavailable = !positioned);
    if (!positioned) {
      setState(
        () => _feedbackMessage ??=
            'No recorded audio is available for this paragraph.',
      );
      return;
    }
    _lastRequestedCursor = widget.selectedCursor();
    await _play(useReaderSelection: false);
  }

  Future<void> playMarginNotesFromParagraph(String cursor) async {
    await _ready;
    if (!mounted) return;
    _navigationUnavailable = false;
    _chapterStartPending = false;
    await _pause();
    final hasMarginNote = _cueItems.entries.any((entry) {
      if (entry.value.sourceCursor != cursor) return false;
      final parts = entry.key.split(':');
      if (parts.length < 2) return false;
      final track = int.tryParse(parts[0]);
      final cueIndex = int.tryParse(parts[1]);
      if (track == null || cueIndex == null) return false;
      return widget.package.tracks[track].cues[cueIndex].role == 'margin_note';
    });
    if (!hasMarginNote) {
      if (mounted) {
        setState(
          () => _feedbackMessage =
              'No recorded margin-note audio is available here.',
        );
      }
      return;
    }
    if (!_includeMarginNotes) {
      setState(() => _includeMarginNotes = true);
      await _save();
    }
    await _seekSelected(
      requestedCursor: cursor,
      requestedRole: 'margin_note',
      force: true,
    );
    await _play();
  }

  Future<void> playMarginNoteFromParagraph(
    String cursor, {
    required int noteOrder,
    required int lineIndex,
  }) async {
    await _ready;
    if (!mounted) return;
    _navigationUnavailable = false;
    _chapterStartPending = false;
    await _pause();
    MapEntry<String, LibrarySpeechItem>? match;
    for (final entry in _cueItems.entries) {
      if (entry.value.sourceCursor != cursor) continue;
      final parts = entry.key.split(':');
      if (parts.length < 2) continue;
      final track = int.tryParse(parts[0]);
      final cueIndex = int.tryParse(parts[1]);
      if (track == null || cueIndex == null) continue;
      final cue = widget.package.tracks[track].cues[cueIndex];
      if (cue.role == 'margin_note' && (cue.noteOrder ?? 0) == noteOrder) {
        match = entry;
        break;
      }
    }
    if (match == null) {
      if (mounted) {
        setState(
          () => _feedbackMessage =
              'No recorded audio is available for this margin note.',
        );
      }
      return;
    }
    final parts = match.key.split(':');
    final trackIndex = int.parse(parts[0]);
    final cueIndex = int.parse(parts[1]);
    final cues = widget.package.tracks[trackIndex].cues;
    final cue = cues[cueIndex];
    if (trackIndex != _index) {
      await _player.stop();
      setState(() {
        _index = trackIndex;
        _trackDuration = Duration.zero;
        _loaded = false;
      });
    }
    if (!_includeMarginNotes) {
      setState(() => _includeMarginNotes = true);
    }
    final cueEnd = cueIndex + 1 < cues.length
        ? cues[cueIndex + 1].start
        : _trackDuration;
    final available = (cueEnd - cue.start).inMilliseconds;
    final fraction = recordedMarginNoteLineStartFraction(cue.text, lineIndex);
    _position =
        cue.start +
        Duration(
          milliseconds: available <= 0 ? 0 : (available * fraction).round(),
        );
    _lastRequestedCursor = cursor;
    _lastCue = null;
    if (_watchOwnsPlayback) {
      await _watchCommand(
        'seek',
        chapter: widget.package.tracks[_index].chapter,
        position: _position,
        play: false,
      );
      await _watchCommand('loop:off');
    } else if (_loaded) {
      await _player.seek(_position);
    }
    _loop = null;
    _loopStart = null;
    _loopEnd = null;
    await _save();
    await _play();
  }

  Future<bool> _seekSelected({
    String? requestedCursor,
    int sourceOffset = 0,
    String? requestedRole,
    bool force = false,
    bool preserveLoop = false,
  }) async {
    final cursor = requestedCursor ?? widget.selectedCursor();
    if (cursor == null || (!force && cursor == _lastRequestedCursor))
      return false;
    final entries = _cueItems.entries.where((entry) {
      if (entry.value.sourceCursor != cursor) return false;
      final parts = entry.key.split(':');
      final cue =
          widget.package.tracks[int.parse(parts[0])].cues[int.parse(parts[1])];
      return requestedRole == null
          ? cue.role != 'margin_note'
          : cue.role == requestedRole;
    });
    if (entries.isEmpty) return false;
    // A body cue takes priority over a chapter-opening alias for the cursor.
    final entry = entries.firstWhere(
      (entry) => !entry.key.contains(':opening:'),
      orElse: () => entries.first,
    );
    final parts = entry.key.split(':');
    final index = int.parse(parts[0]);
    final cueIndex = int.parse(parts[1]);
    final cue = widget.package.tracks[index].cues[cueIndex];
    final opening = entry.key.contains(':opening:');
    Duration? wordPosition;
    if (!opening && sourceOffset > 0) {
      final offset = RecordedSourceCoordinates(
        cue.text,
        entry.value.text,
      ).readerToCue(sourceOffset);
      if (offset != null) wordPosition = recordedWordSeekPosition(cue, offset);
    }
    // A little word lead-in is useful, but it must not place a paragraph loop
    // on the previous cue when the selected word is the first in its cue.
    final destination = opening
        ? Duration.zero
        : preserveLoop &&
              _loop == 'paragraph' &&
              wordPosition != null &&
              wordPosition < cue.start
        ? cue.start
        : wordPosition ?? cue.start;

    // Old positions from stop or seek must never replace the explicit target.
    _changingSource = true;
    try {
      if (_watchOwnsPlayback) {
        if (!await _watchCommand(
          'seek',
          chapter: widget.package.tracks[index].chapter,
          position: destination,
          play: false,
        )) {
          return false;
        }
      } else if (index != _index) {
        await _player.stop();
        if (!mounted) return false;
        _trackDuration = Duration.zero;
        _loaded = false;
      } else if (_loaded) {
        await _player.seek(destination);
      }
      if (!mounted) return false;
      setState(() {
        _index = index;
        _position = destination;
        _lastRequestedCursor = cursor;
        _feedbackMessage = null;
      });
      _lastCue = null;
    } finally {
      _changingSource = false;
    }
    if (preserveLoop) {
      // The native seek retains its loop and binds its paragraph to the new
      // position. The Flutter player stores its boundaries separately.
      if (!_watchOwnsPlayback && _loop == 'paragraph') {
        await _setLoop(
          'paragraph',
          paragraphCueIndex: opening ? null : cueIndex,
        );
      }
    } else {
      await _setLoop('off');
    }
    return true;
  }

  static String _words(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'\[\d+\]'), '')
      .replaceAll('’', "'")
      .replaceAll(RegExp(r"[^a-z0-9']+"), ' ')
      .trim();
  Future<void> _mapCues() async {
    final elapsed = Stopwatch()..start();
    final items = <LibrarySpeechItem>[];
    var cursor = widget.startCursor;
    final seen = <String>{};
    while (mounted && seen.add(cursor) && items.length < 10000) {
      final item = await widget.load(cursor);
      if (item == null) break;
      items.add(item);
      cursor = item.nextCursor;
      if (items.length % 128 == 0) await Future<void>.delayed(Duration.zero);
    }
    if (!mounted) return;
    final normalized = <LibrarySpeechItem, String>{};
    String wordsFor(LibrarySpeechItem item) =>
        normalized.putIfAbsent(item, () => _recordedCueWords(item.text));
    final phraseTokens = <int, List<RegExpMatch>>{};
    final phrasePattern = RegExp(r"[a-zA-Z]+(?:['’][a-zA-Z]+)?");
    var nextItem = 0;
    for (var track = 0; track < widget.package.tracks.length; track++) {
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      final cues = widget.package.tracks[track].cues;
      for (var i = 0; i < cues.length; i++) {
        if (i % 32 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted) return;
        }
        final match = recordedCueItemIndex(
          cues[i],
          items,
          startIndex: nextItem,
          normalizedText: wordsFor,
        );
        if (match >= 0) {
          _cueItems['$track:$i'] = items[match];
          if (i == 0) {
            for (final heading in recordedChapterOpeningItems(items, match)) {
              _cueItems['$track:$i:opening:${heading.sourceCursor}'] = heading;
            }
          }
          for (final alias in cues[i].openingSources) {
            final aliasMatch = recordedCueItemIndex(
              alias,
              items,
              normalizedText: wordsFor,
            );
            if (aliasMatch >= 0 &&
                aliasMatch <= match &&
                items[aliasMatch].sourceCursor == alias.sourceCursor) {
              _cueItems['$track:$i:opening:${alias.sourceCursor}'] =
                  items[aliasMatch];
            }
          }
          nextItem = match;
          var phraseItem = match;
          final source = items[match];
          final coordinates = RecordedSourceCoordinates(
            cues[i].text,
            source.text,
          );
          for (var j = 0; j < cues[i].phrases.length; j++) {
            final timedWord = cues[i].phrases[j];
            final offset = timedWord.sourceOffset == null
                ? null
                : coordinates.cueToReader(timedWord.sourceOffset!);
            final end = timedWord.sourceEndOffset == null
                ? null
                : coordinates.cueToReader(timedWord.sourceEndOffset!);
            if (offset != null && end != null) {
              if (offset >= 0 &&
                  end <= source.text.length &&
                  offset < end &&
                  _words(source.text.substring(offset, end)) ==
                      _words(timedWord.text)) {
                _phraseItems['$track:$i:$j'] = LibrarySpeechItem(
                  cursor: source.cursor,
                  sourceCursor: source.sourceCursor,
                  nextCursor: source.nextCursor,
                  text: source.text,
                  startOffset: offset,
                  sourceLength: source.text.length,
                );
              }
              continue;
            }
            if (timedWord.sourceOffset != null) continue;
            final wantedWords = _words(
              cues[i].phrases[j].text,
            ).split(' ').where((word) => word.isNotEmpty).take(8).toList();
            if (wantedWords.isEmpty) continue;
            for (var n = phraseItem; n < items.length; n++) {
              final words = phraseTokens.putIfAbsent(
                n,
                () => phrasePattern.allMatches(items[n].text).toList(),
              );
              var found = false;
              for (var w = 0; w + wantedWords.length <= words.length; w++) {
                if (List.generate(
                      wantedWords.length,
                      (k) => _words(words[w + k].group(0)!),
                    ).join(' ') !=
                    wantedWords.join(' ')) {
                  continue;
                }
                final source = items[n];
                _phraseItems['$track:$i:$j'] = LibrarySpeechItem(
                  cursor: source.cursor,
                  sourceCursor: source.sourceCursor,
                  nextCursor: source.nextCursor,
                  text: source.text,
                  startOffset: words[w].start,
                  sourceLength: source.text.length,
                );
                phraseItem = n;
                found = true;
                break;
              }
              if (found) break;
            }
          }
        }
      }
    }
    debugPrint(
      'eLibrary recording map: ${widget.package.tracks.length} tracks, '
      '${items.length} text items, ${elapsed.elapsedMilliseconds} ms',
    );
  }

  void _follow(Duration position) {
    final cues = widget.package.tracks[_index].cues;
    final active = _activeCueIndex(position);
    if (active < 0 && cues.isNotEmpty) {
      final opening = _cueItems['$_index:0'];
      final key = '$_index:opening';
      if (opening != null && _lastCue != key) {
        _lastCue = key;
        unawaited(
          widget.reveal(
            LibrarySpeechItem(
              cursor: opening.cursor,
              nextCursor: opening.nextCursor,
              sourceCursor: opening.sourceCursor,
              text: opening.text,
              showSectionStart: true,
            ),
          ),
        );
      }
      return;
    }
    final item = _cueItems['$_index:$active'];
    if (item == null) return;
    final cue = cues[active];
    if (cue.role == 'margin_note') {
      final end = active + 1 < cues.length
          ? cues[active + 1].start
          : _trackDuration;
      final span = (end - cue.start).inMilliseconds;
      final progress = span <= 0
          ? 0.0
          : ((position - cue.start).inMilliseconds / span).clamp(0.0, 1.0);
      final key =
          '$_index:$active:margin-note:${position.inMilliseconds ~/ 400}';
      if (key == _lastCue) return;
      _lastCue = key;
      unawaited(
        widget.reveal(
          LibrarySpeechItem(
            cursor: item.cursor,
            sourceCursor: item.sourceCursor,
            nextCursor: item.nextCursor,
            text: item.text,
            showMarginNotes: true,
            marginNoteIndex: cue.noteOrder ?? 0,
            marginNoteProgress: progress,
          ),
        ),
      );
      return;
    }
    if (recordedChapterOpening(active, position)) {
      final key = '$_index:opening';
      if (_lastCue != key) {
        _lastCue = key;
        unawaited(
          widget.reveal(
            LibrarySpeechItem(
              cursor: item.cursor,
              nextCursor: item.nextCursor,
              sourceCursor: item.sourceCursor,
              text: item.text,
              showSectionStart: true,
            ),
          ),
        );
      }
      return;
    }
    var phraseIndex = 0;
    for (var i = 0; i < cue.phrases.length; i++) {
      if (cue.start + cue.phrases[i].start <= position) phraseIndex = i;
    }
    final phraseKey = '$_index:$active:$phraseIndex';
    final phrase = _phraseItems[phraseKey];
    final key = phrase != null || cue.phrases.isEmpty
        ? '$phraseKey:${position.inMilliseconds ~/ 400}'
        : phraseKey;
    if (key == _lastCue) return;
    if (phrase != null) {
      final start = cue.start + cue.phrases[phraseIndex].start;
      final end = phraseIndex + 1 < cue.phrases.length
          ? cue.start + cue.phrases[phraseIndex + 1].start
          : active + 1 < cues.length
          ? cues[active + 1].start
          : _trackDuration;
      final span = (end - start).inMilliseconds;
      final progress = span <= 0
          ? 0.0
          : ((position - start).inMilliseconds / span).clamp(0.0, 1.0);
      final next = _phraseItems['$_index:$active:${phraseIndex + 1}'];
      final limit = next != null && next.sourceCursor == phrase.sourceCursor
          ? next.startOffset
          : (phrase.startOffset + cue.phrases[phraseIndex].text.length).clamp(
              phrase.startOffset,
              phrase.text.length,
            );
      final offset =
          phrase.startOffset +
          ((limit - phrase.startOffset) * progress).round();
      _lastCue = key;
      unawaited(
        widget.reveal(
          LibrarySpeechItem(
            cursor: phrase.cursor,
            sourceCursor: phrase.sourceCursor,
            nextCursor: phrase.nextCursor,
            text: phrase.text,
            startOffset: offset,
            sourceLength: phrase.text.length,
          ),
        ),
      );
      return;
    }
    final changedParagraph =
        _lastCue == null || !_lastCue!.startsWith('$_index:$active:');
    _lastCue = key;
    var offset = 0;
    if (cue.phrases.isEmpty) {
      final end = active + 1 < cues.length
          ? cues[active + 1].start - const Duration(milliseconds: 750)
          : _trackDuration;
      offset = recordedParagraphFollowOffset(
        position: position,
        start: cue.start,
        end: end,
        textLength: item.text.length,
      );
    }
    if (cue.phrases.isNotEmpty) {
      final wanted = _words(
        cue.phrases[phraseIndex].text,
      ).split(' ').take(8).toList();
      final words = RegExp(
        r"[a-zA-Z]+(?:['’][a-zA-Z]+)?",
      ).allMatches(item.text).toList();
      for (var i = 0; i + wanted.length <= words.length; i++) {
        if (List.generate(
              wanted.length,
              (j) => _words(words[i + j].group(0)!),
            ).join(' ') ==
            wanted.join(' ')) {
          offset = words[i].start;
          break;
        }
      }
    }
    unawaited(_revealPosition(item, offset, changedParagraph));
  }

  late final Future<void> _ready;
  Timer? _saveTimer;
  Future<void> _revealPosition(
    LibrarySpeechItem item,
    int offset,
    bool changedParagraph,
  ) async {
    if (changedParagraph) await widget.reveal(item);
    if (!mounted || offset == 0) return;
    await widget.reveal(
      LibrarySpeechItem(
        cursor: item.cursor,
        sourceCursor: item.sourceCursor,
        nextCursor: item.nextCursor,
        text: item.text,
        startOffset: offset,
        sourceLength: item.text.length,
      ),
    );
  }

  String get _setting => 'library_recorded_audio_position:${widget.bookId}';
  void _keepReaderAwake(bool awake) {
    if (!Platform.isIOS) return;
    unawaited(
      const MethodChannel(
        'studybible/narration_media',
      ).invokeMethod<void>('keepReaderAwake', awake).catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _keepReaderAwake(
      state == AppLifecycleState.resumed &&
          _playing &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
  }

  @override
  void initState() {
    super.initState();
    _readingRate = normalizeSpeechRate(widget.playbackRate);
    WidgetsBinding.instance.addObserver(this);
    WatchLibraryCatalog.playback.addListener(_watchPlaybackChanged);
    _subscriptions.add(
      _player.onPositionChanged.listen((position) {
        if (!mounted ||
            !_playing ||
            _changingSource ||
            _watchOwnsPlayback ||
            _announcingChapter) {
          return;
        }
        setState(() => _position = position);
        if (_playing) {
          if (!_includeMarginNotes &&
              _activeCueIndex(position) >= 0 &&
              widget
                      .package
                      .tracks[_index]
                      .cues[_activeCueIndex(position)]
                      .role ==
                  'margin_note') {
            unawaited(_skipMarginNoteAt(position));
          } else if (_loop == 'paragraph' &&
              _loopEnd != null &&
              position >= _loopEnd!) {
            unawaited(_repeatAt(_loopStart!));
          } else {
            _follow(position);
          }
        }
        _saveTimer ??= Timer(const Duration(seconds: 5), () {
          _saveTimer = null;
          unawaited(_save());
        });
      }),
    );
    _subscriptions.add(
      _player.onDurationChanged.listen((duration) {
        _trackDuration = duration;
      }),
    );
    _subscriptions.add(
      _player.onPlayerComplete.listen((_) {
        if (!_watchOwnsPlayback) unawaited(_complete());
      }),
    );
    _subscriptions.add(
      _player.onPlayerStateChanged.listen((state) {
        if (!mounted || _watchOwnsPlayback || _announcingChapter) return;
        setState(() => _playing = state == PlayerState.playing);
        _keepReaderAwake(_playing);
        _publish();
      }),
    );
    _ready = _initializePosition();
  }

  Future<void> _initializePosition() async {
    try {
      await prepareNarrationPlayer(_player, [_restore(), _mapCues()]);
      if (!mounted) return;
      _watchPlaybackChanged();
      if (_watchOwnsPlayback) return;
      final cursor = widget.readerCursor?.call();
      if (cursor != null) {
        await _seekSelected(requestedCursor: cursor, force: true);
      }
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _restore() async {
    final raw = await AppSettingsService.instance.loadRawSetting(_setting);
    if (!mounted || raw == null) return;
    try {
      final saved = widget.package.remapSavedPosition(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final index = widget.package.tracks.indexWhere(
        (t) => t.chapter == saved['chapter'],
      );
      if (index >= 0) {
        setState(() {
          _index = index;
          _trackDuration = Duration.zero;
          _position = Duration(milliseconds: saved['position_ms'] as int? ?? 0);
          _includeMarginNotes = saved['include_margin_notes'] as bool? ?? true;
        });
      }
    } catch (_) {}
  }

  Future<void> _save() {
    // The native owner persists its own position; stale shelf revisions must
    // never rewind it when a reader is replaced or closed.
    if (_watchOwnsPlayback) return Future.value();
    return AppSettingsService.instance.saveRawSetting(
      _setting,
      jsonEncode({
        'chapter': widget.package.tracks[_index].chapter,
        'position_ms': _position.inMilliseconds,
        'include_margin_notes': _includeMarginNotes,
        'reading_rate': _readingRate,
        if (widget.package.timelineVersion != null)
          'timeline_version': widget.package.timelineVersion,
      }),
    );
  }

  void _publish() => _lease?.update(
    NarrationNowPlaying(
      title: widget.package.title,
      subtitle: widget.package.tracks[_index].title,
      playing: _playing,
      index: _index + 1,
      count: widget.package.tracks.length,
    ),
  );
  Future<void> _play({bool useReaderSelection = true}) async {
    if (_busy || !_playbackAllowed) return;
    final revision = _navigationRevision;
    await _ready;
    if (useReaderSelection) await _navigationReady;
    if (!mounted ||
        _busy ||
        !_playbackAllowed ||
        revision != _navigationRevision)
      return;
    if (_navigationUnavailable) {
      setState(
        () => _feedbackMessage ??=
            'No recorded audio is available for this selection.',
      );
      return;
    }
    final desiredReadingRate = _readingRate;
    final remote = WatchLibraryCatalog.playback.value;
    if (remote != null &&
        remote.nativePlayback &&
        remote.bookId != widget.bookId) {
      await _ready;
      if (!mounted) return;
      final chapter = widget.package.tracks[_index].chapter;
      final position = _position;
      final loop = _loop;
      if (!await _watchCommand('libraryBook:${widget.bookId}')) return;
      if (!await _watchCommand(
        'seek',
        chapter: chapter,
        position: position,
        play: false,
      ))
        return;
      await _watchCommand(
        'loop:${loop == 'paragraph' ? 'verse' : loop ?? 'off'}',
      );
    }
    if (_watchOwnsPlayback) {
      await widget.beforePlay();
      if (!mounted || !_playbackAllowed || revision != _navigationRevision)
        return;
      await _watchCommand('rate:$desiredReadingRate');
      if (!mounted || !_playbackAllowed || revision != _navigationRevision)
        return;
      await _watchCommand('start');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.beforePlay();
      if (!mounted || !_playbackAllowed || revision != _navigationRevision)
        return;
      if (_chapterStartPending) {
        _position = Duration.zero;
      } else if (useReaderSelection) {
        await _seekSelected();
      }
      _lease ??= NarrationMediaSession.instance.start(
        NarrationTransport(
          isPlaying: () => _playing,
          play: () => unawaited(_play()),
          pause: () => unawaited(_pause()),
          next: () => unawaited(_next()),
          previous: () => unawaited(_previousChapter(play: true)),
        ),
      );
      await WatchLibraryCatalog.pauseNative();
      await NarrationMediaSession.instance.activateAudioSession(
        'recorded library audio',
      );
      if (!_loaded) {
        // Keep a completed track available for a chapter or paragraph repeat.
        await _player.setReleaseMode(ReleaseMode.stop);
        final destination = _position;
        _changingSource = true;
        try {
          await _player.setSource(
            DeviceFileSource(widget.package.tracks[_index].file.path),
          );
          await _player.seek(destination);
          _position = destination;
          _loaded = true;
        } finally {
          _changingSource = false;
        }
      }
      _chapterStartPending = false;
      if (!_includeMarginNotes) await _skipMarginNoteAt(_position);
      _follow(_position);
      await _player.setPlaybackRate(_readingRate);
      if (!mounted || !_playbackAllowed || revision != _navigationRevision)
        return;
      await _player.resume();
      _publish();
    } catch (error) {
      if (mounted) {
        setState(
          () => _feedbackMessage = 'Recorded audio could not start: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> pauseForInteraction() async {
    if (!_playing) return;
    // Stop follow callbacks immediately, before the platform pause completes.
    setState(() => _playing = false);
    await _pause();
  }

  Future<void> _cancelRepeat() async {
    _repeatRevision++;
    if (!_announcingChapter) return;
    _announcingChapter = false;
    if (mounted) setState(() => _playing = false);
    await widget.cancelChapterAnnouncement?.call();
  }

  Future<void> _pause() async {
    await _cancelRepeat();
    if (_watchOwnsPlayback) {
      await _watchCommand('pause');
      return;
    }
    await _player.pause();
    await _save();
  }

  Future<void> _previousChapter({required bool play}) =>
      _select(previousRecordedChapterIndex(_index, _position), play: play);

  Future<void> _select(int index, {bool play = false}) async {
    if (_busy) return;
    play = play && _playbackAllowed;
    await _cancelRepeat();
    if (!mounted) return;
    if (_watchOwnsPlayback) {
      await _watchCommand(
        'seek',
        chapter: widget.package.tracks[index].chapter,
        position: Duration.zero,
        play: play,
      );
      return;
    }
    setState(() => _playing = false);
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _chapterStartPending = true;
      _feedbackMessage = null;
      _lastRequestedCursor = widget.selectedCursor();
      _navigationUnavailable = false;
      _index = index;
      _trackDuration = Duration.zero;
      _position = Duration.zero;
      _loaded = false;
      _lastCue = null;
      _loop = null;
      _loopStart = null;
      _loopEnd = null;
    });
    await _save();
    _publish();
    if (play && mounted) {
      await _play();
    } else {
      await _ready;
      if (!mounted) return;
      final first = _cueItems.entries
          .where((entry) => entry.key.startsWith('$index:'))
          .firstOrNull;
      if (first != null) await widget.reveal(first.value);
    }
  }

  Future<void> _complete() async {
    if (!_playbackAllowed) {
      await _pause();
      return;
    }
    if (_loop == 'book') {
      if (_index + 1 < widget.package.tracks.length) {
        await _next();
      } else {
        await _select(0, play: true);
      }
      if (mounted) setState(() => _loop = 'book');
      return;
    }
    if (_loop != null) {
      await _repeatAt(
        _loop == 'paragraph' ? (_loopStart ?? Duration.zero) : Duration.zero,
        announceChapter: _loop == 'chapter',
      );
      return;
    }
    await _next();
  }

  Future<void> _next() async {
    if (_index + 1 < widget.package.tracks.length) {
      await _select(_index + 1, play: true);
    } else {
      await _pause();
      await _player.seek(Duration.zero);
      if (mounted) setState(() => _position = Duration.zero);
      await _save();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WatchLibraryCatalog.playback.removeListener(_watchPlaybackChanged);
    _keepReaderAwake(false);
    _saveTimer?.cancel();
    unawaited(_save());
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _lease?.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }

  String get _loopLabel => _loop == 'book'
      ? 'Looping ${widget.package.title}'
      : _loop == 'paragraph'
      ? 'Looping chapter ${widget.package.tracks[_index].chapter}, paragraph ${(_loopCueIndex ?? 0) + 1}'
      : 'Looping chapter ${widget.package.tracks[_index].chapter}';

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_preparing) {
            return const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Flexible(child: Text('Preparing recording…')),
              ],
            );
          }
          // Leave equal space on each side of Speed so it is centered in
          // the reader, including when the tablet is in Split View.
          final inlineSpeed =
              constraints.maxWidth >=
              (widget.package.hasMarginNotes ? 600 : 505) +
                  (MediaQuery.textScalerOf(context).scale(14) / 14 - 1).clamp(
                        0,
                        3,
                      ) *
                      160;
          final speed = Tooltip(
            message: 'Reading speed',
            child: TextButton.icon(
              onPressed: _showAudioSettings,
              icon: const Icon(Icons.speed, size: 20),
              label: Text('Speed ${readingSpeedLabel(_readingRate)}'),
            ),
          );
          final loop = Tooltip(
            message: _loop == null ? 'Loop off' : _loopLabel,
            triggerMode: TooltipTriggerMode.manual,
            child: BibleLoopControl(
              controlKey: const ValueKey('elibrary-audio-loop'),
              readerName: 'eLibrary',
              active: _loop != null,
              onTap: () => unawaited(_toggleLoop()),
              onLongPress: () => unawaited(_chooseLoop()),
            ),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_feedbackMessage != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _feedbackMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous chapter',
                          onPressed:
                              _busy ||
                                  (_index == 0 && _position == Duration.zero)
                              ? null
                              : () =>
                                    unawaited(_previousChapter(play: _playing)),
                          icon: const Icon(Icons.skip_previous),
                        ),
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => unawaited(_playing ? _pause() : _play()),
                          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                          label: Text(_playing ? 'Pause' : 'Play'),
                        ),
                        IconButton(
                          tooltip: 'Next chapter',
                          onPressed:
                              _busy ||
                                  _index + 1 >= widget.package.tracks.length
                              ? null
                              : () => unawaited(
                                  _select(_index + 1, play: _playing),
                                ),
                          icon: const Icon(Icons.skip_next),
                        ),
                        if (widget.package.hasMarginNotes)
                          IconButton(
                            tooltip: _includeMarginNotes
                                ? 'Margin notes on'
                                : 'Margin notes off',
                            onPressed: _busy
                                ? null
                                : () => unawaited(_toggleMarginNotes()),
                            isSelected: _includeMarginNotes,
                            icon: const Icon(Icons.speaker_notes_off_outlined),
                            selectedIcon: const Icon(
                              Icons.speaker_notes_outlined,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (inlineSpeed) speed,
                  if (inlineSpeed)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: loop,
                      ),
                    )
                  else
                    loop,
                ],
              ),
              if (!inlineSpeed) Center(child: speed),
              if (_loop != null)
                Text(_loopLabel, style: Theme.of(context).textTheme.labelSmall),
            ],
          );
        },
      ),
    ),
  );
}
