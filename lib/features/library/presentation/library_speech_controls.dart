import '../data/bundled_audio_installer.dart';
import 'reading_speed_button.dart';
import '../../../core/audio/watch_playback_handoff.dart';
import 'dart:async';
import '../../../core/audio/local_narration_policy.dart';
import '../../../core/audio/narration_media_session.dart';
import 'package:flutter/material.dart';
import '../../../core/audio/narration_diagnostics.dart';
import '../../../core/theme/app_settings_service.dart';
import '../../reader/presentation/kokoro_mac_test_narrator.dart';
import '../../reader/presentation/narration_pronunciation.dart';
import '../../reader/presentation/pronunciation_editor.dart';
import 'mac_reader_autoscroll_controller.dart';
import 'reader_narration_button.dart';
import 'library_narration_media_controls.dart';
import 'library_speech_queue.dart';
import 'recorded_library_audio_controls.dart';
import 'watch_library_catalog.dart';
import '../data/bundled_audio_setup.dart';
import 'speech_tilt_binding.dart';
import 'reader_tilt_autoscroll_controller.dart';
import 'dart:io';
export 'library_speech_queue.dart';

/// Shared offline speech controls for both eLibrary text reader implementations.
class LibrarySpeechControls extends StatefulWidget {
  const LibrarySpeechControls({
    super.key,
    required this.controller,
    required this.initialCursor,
    required this.load,
    required this.reveal,
    this.revealRecorded,
    this.onRecordedPlay,
    this.recordedStartCursor,
    this.selectedRecordedCursor,
    required this.onPaused,
    required this.bookId,
    this.title = 'Book narration',
    this.author,
    this.bookSourceHash,
    this.tiltController,
    this.prepareRecording,
  });
  @visibleForTesting
  final Future<RecordedLibraryAudioPackage?> Function()? prepareRecording;
  final VoidCallback? onRecordedPlay;
  final MacReaderAutoScrollController controller;
  final String Function() initialCursor;
  final Future<LibrarySpeechItem?> Function(String) load;
  final Future<void> Function(LibrarySpeechItem) reveal;
  final Future<void> Function(LibrarySpeechItem)? revealRecorded;
  final String? recordedStartCursor;
  final String? Function()? selectedRecordedCursor;
  final VoidCallback onPaused;
  final String bookId;

  /// Shown on the lock screen while narrating.
  final String title;
  final String? author;
  final String? bookSourceHash;
  final ReaderTiltAutoScrollController? tiltController;
  @override
  State<LibrarySpeechControls> createState() => LibrarySpeechControlsState();
}

class LibrarySpeechControlsState extends State<LibrarySpeechControls>
    with WidgetsBindingObserver {
  final _recordedKey = GlobalKey<RecordedLibraryAudioControlsState>();
  String? _requestedParagraph;

  Future<void> pauseForInteraction() async {
    widget.controller.pauseNarrationForInteraction();
    await _recordedKey.currentState?.pauseForInteraction();
  }

  int _navigationRevision = 0;

  /// Move the next Play destination without starting narration.
  Future<void> selectForPlayback(
    String cursor, {
    String? endCursor,
    bool exact = false,
  }) async {
    final revision = ++_navigationRevision;
    _requestedParagraph = cursor;
    widget.controller.stopForManualInteraction();
    // Register the destination before any await so Play and audio-follow cannot
    // race the Contents selection with the previous saved position.
    final recorded = _recordedKey.currentState;
    final navigation = recorded?.selectForPlayback(
      cursor,
      endCursor: endCursor,
      exact: exact,
    );
    await _queue.stop();
    if (recorded != null) {
      await navigation;
      return;
    }
    await _ready;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || revision != _navigationRevision) return;
    await _recordedKey.currentState?.selectForPlayback(
      cursor,
      endCursor: endCursor,
      exact: exact,
    );
  }

  Future<void> playMarginNotesFromParagraph(String cursor) async {
    if (!widget.controller.audioEnabled) return;
    await _ready;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !widget.controller.audioEnabled) return;
    final recorded = _recordedKey.currentState;
    if (recorded == null) return;
    await recorded.playMarginNotesFromParagraph(cursor);
  }

  Future<void> playMarginNoteFromParagraph(
    String cursor, {
    required int noteOrder,
    required int lineIndex,
  }) async {
    if (!widget.controller.audioEnabled) return;
    await _ready;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !widget.controller.audioEnabled) return;
    final recorded = _recordedKey.currentState;
    if (recorded == null) return;
    await recorded.playMarginNoteFromParagraph(
      cursor,
      noteOrder: noteOrder,
      lineIndex: lineIndex,
    );
  }

  Future<void> playFromParagraph(String cursor, {int startOffset = 0}) async {
    if (!widget.controller.audioEnabled) return;
    await _ready;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !widget.controller.audioEnabled) return;
    final recorded = _recordedKey.currentState;
    if (recorded != null) {
      await recorded.playFromParagraph(cursor, startOffset: startOffset);
      return;
    }
    if (!LocalNarrationPolicy.canGenerateBooks) {
      _failed('Download a recording for this book to listen on this device.');
      return;
    }
    await _queue.stop();
    if (!mounted || !widget.controller.audioEnabled) return;
    final c = widget.controller;
    c.stopForManualInteraction();
    _requestedParagraph = startOffset > 0
        ? '$cursor|speech:$startOffset'
        : cursor;
    c.updatePreferences(
      MacAutoscrollPreferences(
        baseSpeed: c.baseSpeed,
        lastNonzeroStep: c.lastNonzeroStep,
        maximumStep: c.maximumStep,
        statusBannerMode: c.statusBannerMode,
        audioEnabled: c.audioEnabled,
        announceChapter: c.announceChapter,
        announceVerseNumbers: c.announceVerseNumbers,
        speechRate: c.speechRate,
      ),
    );
    c.setSignedStep(1);
    await _start();
  }

  Completer<void>? _chapterAnnouncement;
  KokoroMacTestNarrator? _speechEngine;
  SpeechTiltBinding? _speechTilt;
  Map<String, String> _rules = {};
  Map<String, String> _deferredRules = {};
  KokoroMacTestNarrator get _narrator {
    final existing = _speechEngine;
    if (existing != null) return existing;
    final engine = KokoroMacTestNarrator(
      onPlaybackComplete: () {
        if (_chapterAnnouncement != null) {
          _finishChapterAnnouncement();
        } else {
          unawaited(_queue.completed());
        }
      },
      onError: (message) {
        if (_chapterAnnouncement != null) {
          NarrationDiagnostics.log('Chapter title could not play: $message');
          _finishChapterAnnouncement();
        } else {
          _failed(message);
        }
      },
    );
    engine.pronunciationCorrections = Map.of(_rules);
    engine.deferredPronunciationCorrections = Map.of(_deferredRules);
    return _speechEngine = engine;
  }

  late final LibrarySpeechQueue _queue;
  late final LibrarySpeechSegmenter _segments;
  late final LibraryNarrationMediaControls _media;
  RecordedLibraryAudioPackage? _recordedPackage;
  bool _firstSegment = true;
  late Future<void> _ready;
  bool _loadingRecording = true;
  String? _recordingError;
  bool _canDownloadRecording = false;
  int _recordingRevision = 0;
  bool _editing = false;
  int _session = 0;

  @override
  void initState() {
    super.initState();
    WatchPlaybackHandoff.register(this, () async {
      widget.controller.pauseNarrationForInteraction();
      await _queue.stop();
      await _recordedKey.currentState?.pauseForInteraction();
    });
    WidgetsBinding.instance.addObserver(this);
    _segments = LibrarySpeechSegmenter((cursor) => widget.load(cursor));
    _queue = LibrarySpeechQueue(
      load: _segments.load,
      reveal: (item) => widget.reveal(item),
      speak: (item) async {
        if (item.spokenText.isEmpty) {
          await _queue.completed();
          return;
        }
        if (!LocalNarrationPolicy.canGenerateBooks) {
          throw const SavedAudioUnavailable(
            'Download a recording for this book to listen on this device.',
          );
        }
        final session = _session;
        final speed = widget.controller.speechRate;
        if (_firstSegment) {
          _firstSegment = false;
          // Buffer a bounded current and next segment before the first play.
          await _narrator.prepare(text: item.spokenText, speed: speed);
          if (!_queue.running || session != _session) return;
          final next = await _segments.load(item.nextCursor);
          if (!_queue.running || session != _session) return;
          if (next != null && next.spokenText.isNotEmpty) {
            await _narrator.prepare(text: next.spokenText, speed: speed);
          }
        }
        if (!_queue.running || session != _session) return;
        await _narrator.speak(
          verseKey: 'library-${widget.bookId}-$session-${item.cursor}',
          text: item.spokenText,
          speed: speed,
        );
        if (_queue.running && session == _session) {
          unawaited(_prefetch(item.nextCursor, session, speed));
        }
      },
      stopAudio: () async {
        await _speechEngine?.stop();
      },
      onEnd: () {
        widget.controller.stopForManualInteraction();
        widget.onPaused();
      },
      onError: (error) => _failed(error.toString()),
    );
    if ((Platform.isIOS || Platform.isAndroid) &&
        widget.tiltController != null) {
      _speechTilt = SpeechTiltBinding(
        widget.controller,
        widget.tiltController!,
        (rate) {
          final engine = _speechEngine;
          if (engine != null) unawaited(engine.setLiveRate(rate));
        },
      );
    }
    _media = LibraryNarrationMediaControls(
      autoscroll: widget.controller,
      title: widget.title,
      author: widget.author,
      next: () => unawaited(_skip(next: true)),
      previous: () => unawaited(_skip(next: false)),
    );
    _ready = _initialize();
    BundledAudioSetup.instance.addListener(_recordingsChanged);
    BundledAudioInstaller.localImportRevision.addListener(
      _localRecordingImported,
    );
    widget.controller.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  Future<void> _prefetch(String cursor, int session, double speed) async {
    try {
      final depth = Platform.isIOS ? KokoroMacTestNarrator.prefetchAhead() : 2;
      for (var i = 0; i < depth; i++) {
        if (!mounted || !_queue.running || session != _session) return;
        final next = await _segments.load(cursor);
        if (!mounted ||
            !_queue.running ||
            session != _session ||
            next == null) {
          return;
        }
        if (next.spokenText.isNotEmpty) {
          await _narrator.prepare(text: next.spokenText, speed: speed);
        }
        cursor = next.nextCursor;
      }
    } catch (_) {
      // Playback reports an error if it later needs an unavailable segment.
    }
  }

  Future<void> _initialize() async {
    // Load speech rules on demand for titles and previews. Recorded narration
    // continues to use the original audio.
    await _refreshRecordedPackage();
    if (_recordedPackage == null && LocalNarrationPolicy.canGenerateBooks) {
      await _loadRules();
    }
  }

  void _localRecordingImported() {
    if (!mounted) return;
    unawaited(() async {
      await pauseForInteraction();
      if (mounted) _ready = _refreshRecordedPackage();
    }());
  }

  void _recordingsChanged() {
    if (mounted &&
        !_loadingRecording &&
        _recordedPackage == null &&
        BundledAudioSetup.instance.complete) {
      _ready = _refreshRecordedPackage();
    }
  }

  Future<void> _refreshRecordedPackage({bool download = false}) async {
    final revision = ++_recordingRevision;
    if (mounted)
      setState(() {
        _loadingRecording = true;
        _recordingError = null;
        _canDownloadRecording = false;
      });
    try {
      final RecordedLibraryAudioPackage? package;
      if (widget.prepareRecording != null) {
        package = await widget.prepareRecording!();
      } else {
        package =
            await RecordedLibraryAudioPackage.find(
              widget.title,
              sourceHash: widget.bookSourceHash,
            ) ??
            await _prepareMissingRecording(download: download);
      }
      final canDownload =
          package == null &&
          widget.prepareRecording == null &&
          await BundledAudioSetup.instance.hasDownloadForSource(
            widget.bookSourceHash,
          );
      if (!mounted || revision != _recordingRevision) return;
      setState(() {
        _recordedPackage = package;
        _canDownloadRecording = canDownload;
        _loadingRecording = false;
        _recordingError = BundledAudioSetup.instance.error;
      });
    } catch (error) {
      NarrationDiagnostics.log('library recording preparation FAILED: $error');
      if (!mounted || revision != _recordingRevision) return;
      setState(() {
        _loadingRecording = false;
        _recordingError = 'Recording preparation could not finish.';
      });
    }
  }

  Future<RecordedLibraryAudioPackage?> _prepareMissingRecording({
    required bool download,
  }) async {
    await BundledAudioSetup.instance.ensureForSource(
      widget.bookSourceHash,
      download: download,
    );
    return RecordedLibraryAudioPackage.find(
      widget.title,
      sourceHash: widget.bookSourceHash,
    );
  }

  Future<void> _loadRules() async {
    final store = AppSettingsService.instance;
    final rules = decodeNarrationPronunciations(
      await store.loadRawSetting('narration_pronunciations_v1'),
    );
    _rules = rules;
    _deferredRules = await loadDeferredNarrationPronunciations(
      rules: rules,
      load: store.loadRawSetting,
      save: store.saveRawSetting,
    );
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final controller = widget.controller;
    if (_editing || !controller.isNarrationMode || !controller.isScrolling) {
      if (_queue.running) {
        unawaited(_queue.stop());
        widget.onPaused();
      }
      return;
    }
    if (_queue.running) return;
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _ready;
      if (!mounted ||
          _editing ||
          !widget.controller.isNarrationMode ||
          !widget.controller.isScrolling ||
          _queue.running) {
        return;
      }
      // A restored audio preference or a remote command must not bypass the
      // same restriction as the visible controls. Recorded playback has its
      // own controls and never starts this synthesis queue.
      if (_recordedPackage != null) return;
      if (!LocalNarrationPolicy.canGenerateBooks) {
        _failed('Download a recording for this book to listen on this device.');
        return;
      }
      ++_session;
      _firstSegment = true;
      final cursor = _requestedParagraph ?? widget.initialCursor();
      _requestedParagraph = null;
      await _queue.start(cursor);
    } catch (error) {
      _failed(error.toString());
    }
  }

  /// Lock-screen skip: next paragraph, or back to the start of this one.
  Future<void> _skip({required bool next}) async {
    final item = _queue.current;
    if (item == null || !_queue.running) return;
    final cursor = next ? item.nextCursor : item.sourceCursor;
    await _queue.stop();
    if (!mounted ||
        _editing ||
        !widget.controller.isNarrationMode ||
        !widget.controller.isScrolling) {
      return;
    }
    ++_session;
    _firstSegment = true;
    await _queue.start(cursor);
  }

  void _failed(String message) {
    NarrationDiagnostics.log('library narration FAILED: $message');
    if (!mounted) return;
    unawaited(_queue.stop());
    widget.controller.stopForManualInteraction();
    widget.onPaused();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Book narration stopped: $message')));
  }

  void _finishChapterAnnouncement() {
    final announcement = _chapterAnnouncement;
    _chapterAnnouncement = null;
    announcement?.complete();
  }

  Future<void> _cancelChapterAnnouncement() async {
    if (_chapterAnnouncement == null) return;
    try {
      await _speechEngine?.stop();
    } finally {
      _finishChapterAnnouncement();
    }
  }

  Future<void> _announceChapterTitle(String title, double speed) async {
    final announcement = Completer<void>();
    _chapterAnnouncement = announcement;
    final releaseBackgroundTime = NarrationMediaSession.instance
        .holdBackgroundTime();
    try {
      final saved = await AppSettingsService.instance.loadRawSetting(
        'narration_pronunciations_v1',
      );
      if (!mounted || _chapterAnnouncement != announcement) return;
      final narrator = _narrator;
      narrator.pronunciationCorrections = decodeNarrationPronunciations(saved);
      await narrator.setLiveRate(speed);
      if (!mounted || _chapterAnnouncement != announcement) return;
      unawaited(
        narrator.speak(
          verseKey: 'library-chapter-title-${++_session}',
          text: title,
          speed: speed,
          preferDictionary: false,
        ),
      );
      await announcement.future.timeout(const Duration(seconds: 25));
    } catch (error) {
      NarrationDiagnostics.log('Chapter title could not play: $error');
      if (_chapterAnnouncement == announcement) {
        await _cancelChapterAnnouncement();
      }
    } finally {
      releaseBackgroundTime();
      if (_chapterAnnouncement == announcement) _finishChapterAnnouncement();
    }
  }

  Future<void> _edit() async {
    _editing = true;
    widget.controller.stopForManualInteraction();
    await _queue.stop();
    await _recordedKey.currentState?.pauseForInteraction();
    await _ready;
    if (!mounted) return;
    if (_recordedPackage != null) {
      _narrator.pronunciationCorrections = decodeNarrationPronunciations(
        await AppSettingsService.instance.loadRawSetting(
          'narration_pronunciations_v1',
        ),
      );
    }
    if (!mounted) return;
    final original = Map<String, String>.of(_narrator.pronunciationCorrections);
    var saved = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PronunciationEditor(
        initial: original,
        onStopPreview: _narrator.stop,
        onPreview: (text, rules) async {
          await _narrator.stop();
          _narrator.pronunciationCorrections = rules;
          await _narrator.speak(
            verseKey: 'library-preview-${++_session}',
            text: text,
            speed: widget.controller.speechRate,
            preferDictionary: false,
          );
        },
        onSave: (rules) async {
          await AppSettingsService.instance.saveRawSetting(
            'narration_pronunciations_v1',
            encodeNarrationPronunciations(rules),
          );
          _narrator.pronunciationCorrections = Map.of(rules);
          unawaited(WatchLibraryCatalog.syncChapterPronunciations(rules));
          saved = true;
        },
      ),
    );
    await _narrator.stop();
    if (!saved) _narrator.pronunciationCorrections = original;
    _editing = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // iOS keeps narrating behind a locked screen; stopping here would end it.
      if (state == AppLifecycleState.paused &&
          _media.keepsSpeakingInBackground) {
        return;
      }
      widget.controller.stopForManualInteraction();
    }
  }

  @override
  void dispose() {
    WatchPlaybackHandoff.unregister(this);
    BundledAudioSetup.instance.removeListener(_recordingsChanged);
    BundledAudioInstaller.localImportRevision.removeListener(
      _localRecordingImported,
    );
    _speechTilt?.dispose();
    _media.dispose();
    widget.controller.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_queue.stop());
    _finishChapterAnnouncement();
    _speechEngine?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final package = _recordedPackage;
    if (package != null) {
      return Offstage(
        offstage: !c.audioEnabled,
        child: RecordedLibraryAudioControls(
          key: _recordedKey,
          playbackEnabled: c.audioEnabled,
          canPlay: () => c.audioEnabled,
          package: package,
          bookId: widget.bookId,
          playbackRate: c.speechRate,
          onPlaybackRateChanged: c.setSpeechRate,
          announceChapterTitle: _announceChapterTitle,
          cancelChapterAnnouncement: _cancelChapterAnnouncement,
          editPronunciations: _edit,
          load: widget.load,
          reveal: widget.revealRecorded ?? widget.reveal,
          startCursor: widget.recordedStartCursor ?? widget.initialCursor(),
          selectedCursor: widget.selectedRecordedCursor ?? () => null,
          readerCursor: widget.initialCursor,
          beforePlay: () async {
            widget.onRecordedPlay?.call();
            c.stopForManualInteraction();
            await _queue.stop();
            await _speechEngine?.stop();
          },
        ),
      );
    }
    if (!c.audioEnabled) return const SizedBox.shrink();
    if (_canDownloadRecording) {
      return Row(
        children: [
          Flexible(
            child: TextButton.icon(
              onPressed: () {
                _ready = _refreshRecordedPackage(download: true);
              },
              icon: const Icon(Icons.download_outlined),
              label: Text(
                _recordingError == null
                    ? 'Download recording'
                    : 'Retry recording download',
              ),
            ),
          ),
          if (LocalNarrationPolicy.canGenerateBooks)
            ReaderNarrationButton(
              controller: c,
              playLabel: 'Voice',
              pauseLabel: 'Voice',
              onPause: c.stopForManualInteraction,
            ),
        ],
      );
    }
    if (_loadingRecording || !LocalNarrationPolicy.canGenerateBooks) {
      return SizedBox(
        height: 56,
        child: Row(
          children: [
            if (_loadingRecording) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              const Flexible(child: Text('Preparing recording…')),
            ] else ...[
              Flexible(
                child: Text(
                  _recordingError ?? 'Recording is not available yet.',
                ),
              ),
              TextButton(
                onPressed: () {
                  _ready = _refreshRecordedPackage();
                },
                child: const Text('Retry'),
              ),
            ],
          ],
        ),
      );
    }
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          ReaderNarrationButton(
            controller: c,
            playLabel: 'Voice',
            pauseLabel: 'Voice',
            onPause: c.stopForManualInteraction,
          ),
          if (Theme.of(context).platform == TargetPlatform.macOS)
            Expanded(
              child: Center(
                child: ReadingSpeedButton(
                  speed: c.speechRate,
                  onChanged: c.setSpeechRate,
                ),
              ),
            )
          else ...[
            ReadingSpeedButton(speed: c.speechRate, onChanged: c.setSpeechRate),
            const Spacer(),
          ],
          TextButton.icon(
            onPressed: _edit,
            icon: const Icon(Icons.record_voice_over),
            label: const Text('Pronunciations'),
          ),
        ],
      ),
    );
  }
}
