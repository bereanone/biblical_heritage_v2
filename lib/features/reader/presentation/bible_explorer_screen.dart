import '../../../core/audio/watch_playback_handoff.dart';
import '../../library/presentation/watch_library_catalog.dart';
import '../../library/presentation/watch_library_reader_coordinator.dart';
import '../../../core/navigation/app_route_observer.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../utilities/presentation/elibrary_download_indicator.dart';
import '../../../core/audio/narration_diagnostics.dart';
import '../../../core/audio/narration_media_session.dart';
import '../../../core/database/study_bible_database.dart';
import '../../../core/theme/app_settings_service.dart';
import '../../../core/theme/app_theme_mode.dart';
import '../../../core/theme/theme_preferences.dart';
import '../../library/presentation/library_screen.dart';
import '../../library/presentation/mac_reader_autoscroll_controller.dart';
import '../../library/presentation/mac_reader_autoscroll_controls.dart';
import '../../library/presentation/reader_narration_button.dart';
import '../../library/presentation/reader_tilt_autoscroll_controller.dart';
import '../../library/presentation/reader_tilt_autoscroll_controls.dart';
import '../../library/presentation/reader_tilt_motion_source.dart';
import '../../library/presentation/reader_tilt_preferences.dart';
import '../../library/presentation/reading_speed_button.dart';
import '../../library/presentation/speech_tilt_binding.dart';
import '../data/highlights_repository.dart';
import '../data/bible_markup_repository.dart';
import '../data/highlight_groups_repository.dart';
import '../data/history_log_service.dart';
import '../data/navigation_history_service.dart';
import '../data/bible_memory_repository.dart';
import 'bible_memory_screen.dart';
import 'bible_narration_media_controls.dart';
import 'bible_loop_announcement_settings.dart';
import 'bible_audio_settings.dart';
import 'bible_audio_startup_preferences.dart';
import 'bible_loop_picker.dart';
import 'bible_playback_skip.dart';
import 'bible_watch_remote.dart';
import 'bundled_bible_audio_narrator.dart';
import 'bible_visible_location_controller.dart';
import 'bible_translation_screen.dart';
import 'kokoro_mac_test_narrator.dart';
import 'pronunciation_editor.dart';
import 'narration_pronunciation.dart';
import 'highlight_popup.dart';
import 'viewer_body.dart';
import 'viewer_bottom_bar.dart';
import '../../promises/presentation/promises_dialog.dart';
import '../../promises/presentation/add_promise_dialog.dart';
import 'commentary_research_screen.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../journal/data/journal_repository.dart';
import '../../journal/presentation/study_location_notes.dart';
import 'cross_reference_panel.dart';
import 'viewer_data_controller.dart';
import 'viewer_history_sheet.dart';
import 'viewer_interlinear_body.dart';
import 'viewer_interlinear_settings.dart';
import 'viewer_interlinear_settings_sheet.dart';
import 'markup_settings_screen.dart';
import 'bible_explorer_range_interaction.dart';
import 'viewer_mode_popup.dart';
import 'viewer_presentation_settings.dart';
import 'viewer_reference_picker.dart';
import 'viewer_return_bar.dart';
import 'viewer_range_actions_sheet.dart';
import 'viewer_range_selection.dart';
import 'viewer_selection_clipboard.dart';
import 'viewer_markup_applier.dart';
import 'viewer_markup_span_builder.dart';
import 'viewer_passage_models.dart';
import 'viewer_strongs_launcher.dart';
import 'viewer_strongs_page_two.dart';
import 'viewer_strongs_repository.dart';
import 'viewer_top_bar.dart';
import 'viewer_search_dialog.dart';
import 'viewer_search_models.dart';
import 'viewer_topic_picker.dart';
import 'presentation_prep/tag_presentation_prep_launcher.dart';
import 'presentation_prep/tag_presentation_prep_models.dart';
import 'presentation_prep/tag_saved_presentations_screen.dart';
import 'reader_autoscroll_diagnostics.dart';
import 'rapid_tag_state.dart';
import 'tag_quick_apply_helper.dart';
import 'tag_screen_launcher.dart';

part 'bible_explorer_navigation.dart';
part 'bible_explorer_range_actions.dart';

const double _defaultFontScale = 1.3;
const double _minFontScale = 0.8;
const double _maxFontScale = 2.4;
const double _fontStep = 0.1;
final _bibleSpeechRates = List<double>.generate(16, (step) => (15 + step) / 20);

enum _BibleLoopMode { off, verse, chapter, book }

class _LexicalSourceContext {
  const _LexicalSourceContext({
    required this.blockId,
    required this.reference,
    required this.phrase,
    required this.tokenIndex,
    required this.strongsId,
    required this.readerPosition,
    this.morphologyTag,
    this.alternateStrongsIds = const [],
    this.occurrenceState = const ViewerStrongsOccurrenceViewState(),
    this.panelScrollOffset = 0,
    this.returnToOccurrences = false,
  });

  final int blockId;
  final String reference;
  final String phrase;
  final int tokenIndex;
  final String strongsId;
  final List<String> alternateStrongsIds;
  final ViewerReaderScrollPosition? readerPosition;
  final String? morphologyTag;
  final ViewerStrongsOccurrenceViewState occurrenceState;
  final double panelScrollOffset;
  final bool returnToOccurrences;

  _LexicalSourceContext withStrongsId(String id) => _LexicalSourceContext(
    blockId: blockId,
    reference: reference,
    phrase: phrase,
    tokenIndex: tokenIndex,
    strongsId: id,
    readerPosition: readerPosition,
    morphologyTag: morphologyTag,
    alternateStrongsIds: alternateStrongsIds,
  );

  _LexicalSourceContext withOccurrenceState(
    ViewerStrongsOccurrenceViewState state,
  ) => _LexicalSourceContext(
    blockId: blockId,
    reference: reference,
    phrase: phrase,
    tokenIndex: tokenIndex,
    strongsId: strongsId,
    alternateStrongsIds: alternateStrongsIds,
    readerPosition: readerPosition,
    morphologyTag: morphologyTag,
    occurrenceState: state,
    panelScrollOffset: panelScrollOffset,
    returnToOccurrences: true,
  );

  _LexicalSourceContext withPanelScrollOffset(double offset) =>
      _LexicalSourceContext(
        blockId: blockId,
        reference: reference,
        phrase: phrase,
        tokenIndex: tokenIndex,
        strongsId: strongsId,
        alternateStrongsIds: alternateStrongsIds,
        readerPosition: readerPosition,
        morphologyTag: morphologyTag,
        occurrenceState: occurrenceState,
        panelScrollOffset: offset,
      );
}

bool get _usePhoneReaderToolbar => Platform.isIOS || Platform.isAndroid;

bool get _readerShortcutsAvailable =>
    Platform.isMacOS || _usePhoneReaderToolbar;

bool get _usesBundledBibleAudio =>
    Platform.isIOS || Platform.isAndroid || Platform.isMacOS;

class BibleExplorerScreen extends StatefulWidget {
  const BibleExplorerScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    this.showJournalShortcut = true,
    this.initialLocation,
    this.sourceReturnLabel,
  });

  final AppThemeMode themeMode;
  final ValueChanged<AppThemeMode> onThemeChanged;
  final bool showJournalShortcut;
  final BibleVisibleLocation? initialLocation;
  final String? sourceReturnLabel;

  static Future<void> openCitedVerse(
    BuildContext context,
    BibleVisibleLocation location, {
    required String returnLabel,
  }) => Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ValueListenableBuilder<AppThemeMode>(
        valueListenable: ThemePreferences.themeModeListenable,
        builder: (_, mode, _) => BibleExplorerScreen(
          themeMode: mode,
          onThemeChanged: ThemePreferences.instance.saveThemeMode,
          initialLocation: location,
          sourceReturnLabel: returnLabel,
          showJournalShortcut: false,
        ),
      ),
    ),
  );

  @override
  State<BibleExplorerScreen> createState() => _BibleExplorerScreenState();
}

class _BibleExplorerScreenState extends State<BibleExplorerScreen>
    with WidgetsBindingObserver, RouteAware {
  PageRoute<dynamic>? _watchReaderRoute;
  String _viewerStatus = 'Loading Bible Explorer...';
  String? _viewerLoadError;
  String? _feedbackMessage;
  int _bookNumber = 1;
  int _chapter = 1;
  int _verse = 1;
  double _fontScale = _defaultFontScale;
  final ValueNotifier<double> _referencePickerFontScale = ValueNotifier(1.3);
  bool _interlinearEnabled = false;
  ViewerInterlinearSettings _interlinearSettings =
      const ViewerInterlinearSettings();
  ViewerReaderScrollPosition? _latestReaderScrollPosition;
  ViewerReaderScrollPosition? _readerRestoreScrollPosition;
  int? _selectedMappedBlockId;
  int? _selectedMappedTokenIndex;
  _LexicalSourceContext? _lexicalReturnContext;
  PromiseReturnPosition? _promiseReturnPosition;
  bool _openingPromises = false;
  bool _hideSourceReturn = false;
  Future<void> _openPromises({PromiseReturnPosition? returnPosition}) async {
    if (_openingPromises) return;
    _openingPromises = true;
    try {
      _stopReaderAutoscroll();
      await _bundledNarrator?.pause();
      await _kokoroNarrator.stop();
      if (!mounted) return;
      PromiseReturnPosition? pending;
      final block = await showPromisesDialog(
        context,
        returnPosition: returnPosition,
        onOpenPassage: (position) => pending = position,
      );
      if (!mounted) return;
      if (block != null) {
        setState(() => _promiseReturnPosition = pending);
        await _navigateToBlockId(block, recordHistory: true);
        await _locationPersistence.flush();
      }
      if (mounted) _readerFocusNode.requestFocus();
    } finally {
      _openingPromises = false;
    }
  }

  bool get _fullInterlinear =>
      _interlinearEnabled &&
      _interlinearSettings.displayStyle ==
          ViewerInterlinearDisplayStyle.fullInterlinear;
  PresentationAspectRatioPreset _presentationAspectRatio =
      PresentationAspectRatioPreset.auto;
  String? _lastSearchTerm;
  BibleSearchSession? _activeBibleSearchSession;
  bool _isBibleSearchNavigationActive = false;
  ViewerRangeSelection _rangeSelection = const ViewerRangeSelection();
  int _highlightRefreshTick = 0;
  Set<String> _studyNoteLocations = const {};
  int _studyNoteRequest = 0;
  int _navigationTick = 0;
  int? _defaultHighlightGroupId;
  HighlightGroupRecord? _defaultHighlightGroup;
  int _lastTagTabIndex = 0;
  final RapidTagState _rapidTagState = RapidTagState();
  final ViewerDataController _viewerData = ViewerDataController();
  final CallbackReaderAutoScrollTarget _tiltScrollTarget =
      CallbackReaderAutoScrollTarget();
  late final ReaderTiltAutoScrollController _tiltAutoScroll;
  MacReaderAutoScrollController? _macAutoScroll;
  late final bool _usesMacAutoscroll;
  final FocusNode _readerFocusNode = FocusNode(
    debugLabel: 'bible-reader-keyboard-focus',
  );
  bool _readerShortcutsSuspended = false;
  int _lastMacAutoscrollStatusRevision = 0;
  final ReaderTiltPreferencesStore _tiltPreferencesStore =
      const ReaderTiltPreferencesStore();
  bool _isRapidTagApplying = false;
  bool _viewerReady = false;
  int? _anchorBlockId;
  int? _selectedBlockId;
  bool _selectedIsVisible = false;
  final Map<int, String> _bookNames = <int, String>{};
  final BibleLiveReferenceController _liveVisibleLocation =
      BibleLiveReferenceController();
  late final KokoroMacTestNarrator _kokoroNarrator;
  BundledBibleAudioNarrator? _bundledNarrator;
  BibleVisibleLocation? _spokenBundledLocation;
  late final Future<void> _audioPreferencesReady;
  bool _bundledSkipInProgress = false;
  _BibleLoopMode _bibleLoopMode = _BibleLoopMode.off;
  _BibleLoopMode _lastBibleLoopMode = _BibleLoopMode.chapter;
  BibleVisibleLocation? _bibleLoopTarget;
  final BibleLoopAnnouncementSettingsStore _loopAnnouncementStore =
      const BibleLoopAnnouncementSettingsStore();
  BibleLoopAnnouncementSettings _loopAnnouncements =
      const BibleLoopAnnouncementSettings();
  late final Future<void> _loopAnnouncementsReady;
  int _narrationSession = 0;
  int? _narrationBlockId;
  bool _narrationRunning = false;
  bool _watchPlaybackReady = false;
  bool _narrationPrimed = false;
  bool _lastAudioEnabled = false;
  late final Future<void> _pronunciationsReady;
  final List<int> _crossReferenceReturnBlockIds = <int>[];
  late final BibleLocationPersistenceCoordinator _locationPersistence;
  bool _wasTiltAutoScrollActive = false;
  SpeechTiltBinding? _speechTilt;
  BibleNarrationMediaControls? _narrationMedia;
  final BibleWatchRemote _watchRemote = BibleWatchRemote.instance;
  Map<String, Object?>? _nativeWatchPlayback;
  bool _watchHandoffInProgress = false;

  @override
  void initState() {
    super.initState();
    JournalRepository.instance.studyLocationsChanged.addListener(
      _reloadStudyNotes,
    );
    unawaited(_reloadStudyNotes());
    _loopAnnouncementsReady = _loopAnnouncementStore.load().then((settings) {
      if (mounted) setState(() => _loopAnnouncements = settings);
    });
    _kokoroNarrator = KokoroMacTestNarrator(
      onPlaybackComplete: _advanceNarration,
      onError: _narrationFailed,
    );
    if (_usesBundledBibleAudio) {
      _bundledNarrator = BundledBibleAudioNarrator(
        onSegmentStart: _followBundledSegment,
        onChapterComplete: _advanceBundledChapter,
        onError: _narrationFailed,
      );
    }
    _pronunciationsReady = AppSettingsService.instance
        .loadRawSetting('narration_pronunciations_v1')
        .then((value) async {
          final rules = decodeNarrationPronunciations(value);
          _kokoroNarrator.pronunciationCorrections = rules;
          _kokoroNarrator.deferredPronunciationCorrections =
              await loadDeferredNarrationPronunciations(
                rules: rules,
                load: AppSettingsService.instance.loadRawSetting,
                save: AppSettingsService.instance.saveRawSetting,
              );
        });
    WidgetsBinding.instance.addObserver(this);
    _locationPersistence = BibleLocationPersistenceCoordinator(
      writer: (location) => NavigationHistoryService.instance.saveSelection(
        blockId: location.blockId,
        book: location.bookNumber,
        chapter: location.chapter,
        verse: location.verse,
      ),
    );
    _liveVisibleLocation.addListener(_onLiveVerseChanged);
    _tiltAutoScroll = ReaderTiltAutoScrollController(
      motionSource: PlatformReaderTiltMotionSource(),
      scrollTarget: _tiltScrollTarget,
      settings: Platform.isIOS
          ? const ReaderTiltAutoScrollSettings(
              maximumSpeedPixelsPerSecond: 240,
              hardSafetyCapPixelsPerSecond: 240,
            )
          : const ReaderTiltAutoScrollSettings(),
    )..addListener(_onTiltAutoScrollChanged);
    // narrationControlsPacing below is unconditionally true, so on every
    // platform this controller runs in narration mode (block-advance on
    // speech completion), never continuous pixel autoscroll — safe to widen
    // to iOS now that the Kokoro engine is confirmed to synthesize audio
    // there (see kokoro_speech_worker.dart's platform-conditional `lang`).
    _usesMacAutoscroll =
        Platform.isMacOS || Platform.isWindows || _usesBundledBibleAudio;
    if (_usesMacAutoscroll) {
      _macAutoScroll = MacReaderAutoScrollController(
        scrollTarget: _tiltScrollTarget,
        narrationControlsPacing: true,
      )..addListener(_onMacAutoscrollChanged);
      _audioPreferencesReady = AppSettingsService.instance
          .loadMacAutoscrollPreferences()
          .then((value) async {
            if (mounted) {
              final startup = BibleAudioStartupPreferences.currentProcess.apply(
                value,
                android: Platform.isAndroid,
              );
              _macAutoScroll?.updatePreferences(startup);
              // Keep this launch's startup choice when the reader is reopened.
              // Subsequent manual changes use the existing preference saver.
              if (!identical(startup, value)) {
                await AppSettingsService.instance.saveMacAutoscrollPreferences(
                  startup,
                );
              }
            }
          });
    }
    if (_usesBundledBibleAudio && _macAutoScroll != null) {
      _speechTilt = SpeechTiltBinding(
        _macAutoScroll!,
        _tiltAutoScroll,
        (rate) => unawaited(_bundledNarrator!.setRate(rate)),
      );
      _narrationMedia = BibleNarrationMediaControls(
        autoscroll: _macAutoScroll!,
        location: _liveVisibleLocation,
        bookNames: _bookNames,
        chapterOnly: true,
        skip: (delta) => unawaited(_skipNarration(delta)),
      );
    }
    if (Platform.isIOS) {
      WatchPlaybackHandoff.register(this, () async {
        _macAutoScroll?.setSignedStep(0);
        await _bundledNarrator?.pause();
        await _kokoroNarrator.stop();
      });
      unawaited(
        _watchRemote.attach(_handleWatchCommand).then((state) {
          if (!mounted) return;
          if (state?['nativePlayback'] == true ||
              state?['remoteSelection'] == true) {
            _nativeWatchPlayback = state;
            unawaited(_adoptNativeWatchPlayback());
          } else {
            _publishWatchState();
          }
        }),
      );
    }
    _loadTiltPreferences();
    _initializeViewer();
    _loadViewerSettings();
    _loadInterlinearSettings();
    unawaited(_reloadDefaultHighlight());
    AppSettingsService.instance.loadLastTagTabIndex().then((index) {
      if (!mounted) return;
      setState(() => _lastTagTabIndex = index.clamp(0, 1).toInt());
    });
    AppSettingsService.instance.loadPresentationAspectRatioPreset().then((
      preset,
    ) {
      if (!mounted) return;
      setState(() => _presentationAspectRatio = preset);
    });
  }

  void _showReaderFeedback(
    BuildContext context,
    String message, {
    required double fontScale,
    bool isRapid = false,
  }) {
    if (!isRapid && mounted) setState(() => _feedbackMessage = message);
  }

  void _bumpMarkupRefresh() {
    if (!mounted) return;
    setState(() {
      _highlightRefreshTick += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_viewerReady || _anchorBlockId == null) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          _viewerLoadError == null
                              ? _viewerStatus
                              : 'Bible Explorer could not finish loading.',
                          textAlign: TextAlign.center,
                        ),
                        if (_viewerLoadError != null) ...[
                          const SizedBox(height: 12),
                          SelectableText(
                            _viewerLoadError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton(
                              onPressed: _initializeViewer,
                              child: const Text('Retry'),
                            ),
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              child: const Text('Back'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final passage = _buildCurrentPassage();
    final baseBibleFontSize =
        (theme.textTheme.bodyLarge?.fontSize ?? 16) * _fontScale;

    final reader = PopScope(
      canPop: _crossReferenceReturnBlockIds.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          unawaited(_locationPersistence.resumeAndFlush());
        } else if (_crossReferenceReturnBlockIds.isNotEmpty) {
          final sourceBlockId = _crossReferenceReturnBlockIds.removeLast();
          unawaited(_navigateToBlockId(sourceBlockId, recordHistory: false));
          setState(() {});
        }
      },
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Embedded in the Journal split view, this screen can be squeezed
                  // far shorter than a full-screen reader (e.g. an unfolded Duo with
                  // the keyboard up). Drop the optional playback row first so the
                  // fixed chrome doesn't overflow the available height.
                  final tightVerticalSpace = constraints.maxHeight < 420;
                  return Column(
                children: [
                  if (_feedbackMessage != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          _feedbackMessage!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  ValueListenableBuilder<BibleVisibleLocation?>(
                    valueListenable: _liveVisibleLocation,
                    builder: (context, liveLocation, _) {
                      final displayLocation = resolveBibleReaderLocation(
                        visibleLocation: liveLocation,
                        playbackLocation: _activePlaybackLocation,
                        fallbackLocation: BibleVisibleLocation(
                          blockId: _anchorBlockId!,
                          bookNumber: _bookNumber,
                          chapter: _chapter,
                          verse: _verse,
                        ),
                        bookNamesByNumber: _bookNames,
                      );
                      return ViewerTopBar(
                        roundedToolbar: Platform.isMacOS || _usePhoneReaderToolbar,
                        onBibleVersions: () =>
                            _openBibleVersions(displayLocation),
                        onOpenJournal: widget.showJournalShortcut
                            ? () {
                                _stopReaderAutoscroll();
                                unawaited(JournalScreen.open(context));
                              }
                            : null,
                        bookName: displayLocation.bookName,
                        chapter: displayLocation.chapter,
                        verse: displayLocation.verse,
                        fontScale: _fontScale,
                        baseBibleFontSize: baseBibleFontSize,
                        onSearch: () {
                          _stopReaderAutoscroll();
                          _openSearch(context);
                        },
                        onPaintSelection:
                            _rangeSelection.hasCompletedRange &&
                                _defaultHighlightGroupId != null
                            ? _applyDefaultMarkup
                            : null,
                        onColorSetup: _openMarkupSettings,
                        highlightColor: _defaultHighlightGroup?.color,
                        highlightName: _defaultHighlightGroup?.name,
                        onSavedPresentations: () {
                          _stopReaderAutoscroll();
                          _openSavedPresentations();
                        },
                        onStandardTag: () {
                          _stopReaderAutoscroll();
                          _openTagButton();
                        },
                        onDollarTag: () {
                          _stopReaderAutoscroll();
                          _openDollarTagButton();
                        },
                        onRapidTag: () {
                          _stopReaderAutoscroll();
                          _openRapidTagButton();
                        },
                        activeFamily: null,
                        onTopics: () {
                          _stopReaderAutoscroll();
                          _openTopics(context);
                        },
                        onChoosePassage: () {
                          _stopReaderAutoscroll();
                          _openReferencePicker(context, displayLocation);
                        },
                      );
                    },
                  ),
                  const ELibraryDownloadIndicator(),
                  if (!Platform.isAndroid)
                    ReaderTiltAutoScrollActiveIndicator(
                      controller: _tiltAutoScroll,
                    ),
                  Expanded(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) {
                        _macAutoScroll?.pauseNarrationForInteraction();
                        if (_usesMacAutoscroll) {
                          _readerFocusNode.requestFocus();
                        }
                        if (_tiltAutoScroll.isActive) {
                          _tiltAutoScroll.showStatusBanner();
                        }
                      },
                      child: _fullInterlinear
                          ? ValueListenableBuilder<BibleVisibleLocation?>(
                              valueListenable: _liveVisibleLocation,
                              builder: (context, visible, _) {
                                final active = resolveBibleActiveLocation(
                                  visibleLocation: visible,
                                  playbackLocation: _activePlaybackLocation,
                                );
                                return ViewerInterlinearBody(
                                  key: ValueKey(
                                    'interlinear-reader-$_navigationTick',
                                  ),
                                  passage: passage,
                                  selectedBookNumber:
                                      active?.bookNumber ?? _bookNumber,
                                  selectedChapter: active?.chapter ?? _chapter,
                                  selectedVerse: active?.verse ?? _verse,
                                  fontScale: _fontScale,
                                  settings: _interlinearSettings,
                                  onSelectVerse: _selectLine,
                                  onOpenCrossReferences: _openCrossReferences,
                                  onOpenStudyNotes: _openVerseStudyNotes,
                                  studyNoteLocations: _studyNoteLocations,
                                  onSelectBlockId: _openBlockId,
                                  onTapSelectedRange: _openRangeActions,
                                  rangeSelection: _rangeSelection,
                                  highlightRefreshTick: _highlightRefreshTick,
                                  navigationTick: _navigationTick,
                                );
                              },
                            )
                          : ViewerBody(
                              key: ValueKey('standard-reader-$_navigationTick'),
                              anchorBlockId: _anchorBlockId!,
                              data: _viewerData,
                              bookNamesByNumber: _bookNames,
                              selectedBlockId: _selectedBlockId,
                              liveLocation: _liveVisibleLocation,
                              playbackLocation: _activePlaybackLocation,
                              fontScale: _fontScale,
                              onVisibleIdChanged: _handleVisibleBlockChanged,
                              onSelectionVisibilityChanged:
                                  _handleSelectedVisibilityChanged,
                              onSelectVerse: _selectLine,
                              onOpenCrossReferences: _openCrossReferences,
                              onOpenStudyNotes: _openVerseStudyNotes,
                              studyNoteLocations: _studyNoteLocations,
                              onSelectVerseNumber: _selectMarkupAnchor,
                              onSelectVerseNumberLongPressMove:
                                  _dragVerseAnchor,
                              onSelectTokenLongPress: _selectTokenAnchor,
                              onTokenLongPressEnd: _finishTokenSelection,
                              onDismissSelection: () {
                                setState(() {
                                  _rangeSelection = _rangeSelection.clear();
                                });
                              },
                              onMoveSelectionEndpoint:
                                  (start, blockId, tokenIndex) {
                                    setState(() {
                                      _rangeSelection = _rangeSelection
                                          .moveEndpoint(
                                            start: start,
                                            blockId: blockId,
                                            tokenIndex: tokenIndex,
                                          );
                                    });
                                  },
                              onSelectTokenLongPressMove: _dragTokenAnchor,
                              onTapSelectedRange: _openRangeActions,
                              underlineMappedStrongs: _interlinearEnabled,
                              selectedMappedBlockId: _selectedMappedBlockId,
                              selectedMappedTokenIndex:
                                  _selectedMappedTokenIndex,
                              onTapMappedPhrase: _interlinearEnabled
                                  ? _openMappedPhrase
                                  : null,
                              restoreScrollPosition:
                                  _readerRestoreScrollPosition,
                              onScrollPositionChanged: (position) =>
                                  _latestReaderScrollPosition = position,
                              rangeSelection: _rangeSelection,
                              highlightRefreshTick: _highlightRefreshTick,
                              navigationTick: _navigationTick,
                              autoScrollTarget: _tiltScrollTarget,
                              onManualScroll: () {
                                _liveVisibleLocation.clearSelected();
                                _macAutoScroll?.stopForManualInteraction();
                                _tiltAutoScroll.stopForManualInteraction();
                              },
                            ),
                    ),
                  ),
                  if (_promiseReturnPosition != null)
                    PromiseReturnBar(
                      position: _promiseReturnPosition!,
                      onReturn: (position) =>
                          _openPromises(returnPosition: position),
                      onDismiss: () =>
                          setState(() => _promiseReturnPosition = null),
                    ),
                  if (_lexicalReturnContext case final source?)
                    ViewerReturnBar(
                      label: 'Back to ${source.reference}',
                      dismissLabel: 'Dismiss return to word',
                      onReturn: _returnToLexicalSource,
                      onDismiss: () =>
                          setState(() => _lexicalReturnContext = null),
                    ),
                  if (widget.sourceReturnLabel case final label?
                      when !_hideSourceReturn)
                    ViewerReturnBar(
                      label: label,
                      dismissLabel: 'Dismiss return to source',
                      onReturn: () => Navigator.of(context).pop(),
                      onDismiss: () => setState(() => _hideSourceReturn = true),
                    ),
                  if (!_fullInterlinear &&
                      _macAutoScroll != null &&
                      !tightVerticalSpace)
                    _speechControls(),
                  ViewerBottomBar(
                    themeMode: widget.themeMode,
                    onToggleThemeMode: _toggleThemeMode,
                    bookNumber: _bookNumber,
                    interlinearEnabled: _interlinearEnabled,
                    readerAllowsAutoscroll: !_fullInterlinear,
                    onToggleInterlinear: _toggleInterlinearMode,
                    onHistory: () {
                      _stopReaderAutoscroll();
                      _openHistory();
                    },
                    onLibrary: () {
                      _stopReaderAutoscroll();
                      _openLibrary();
                    },
                    onPromises: _readerShortcutsAvailable
                        ? _openPromises
                        : null,
                    onAdultLesson: _readerShortcutsAvailable
                        ? _openAdultLesson
                        : null,
                    usePhoneShortcutLayout: _usePhoneReaderToolbar,
                    onDecreaseFont: _decreaseFont,
                    onIncreaseFont: _increaseFont,
                    tiltAutoScrollController: _tiltAutoScroll,
                    onToggleTiltAutoScroll: _toggleTiltAutoScroll,
                    onOpenTiltAutoScrollSettings: _openTiltSettings,
                    macAutoScrollController: _macAutoScroll,
                    onToggleMacAutoScroll: _toggleMacAutoscroll,
                    onOpenMacAutoScrollSettings: _openMacAutoscrollSettings,
                    onCommentary: () {
                      _stopReaderAutoscroll();
                      _openCommentary();
                    },
                    onMemory: () {
                      _stopReaderAutoscroll();
                      _openBibleMemory();
                    },
                    onMode: () {
                      _stopReaderAutoscroll();
                      _openMode();
                    },
                    canDecreaseFont: _fontScale > _minFontScale,
                    canIncreaseFont: _fontScale < _maxFontScale,
                    backgroundColor:
                        Theme.of(context).bottomAppBarTheme.color ??
                        Theme.of(context).colorScheme.surface,
                  ),
                ],
                  );
                },
              ),
            ),
            if (!kReleaseMode && _showAutoScrollDiagnosticPanel)
              _AutoScrollDiagnosticPanel(controller: _tiltAutoScroll),
          ],
        ),
      ),
    );
    final audioEnabled = _macAutoScroll?.audioEnabled ?? false;
    final scaledLabelSize = MediaQuery.textScalerOf(context).scale(14);
    final stackSpeed =
        _usesBundledBibleAudio &&
        !_fullInterlinear &&
        audioEnabled &&
        !_bibleSpeedFitsInline(context);
    final guardedReader = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        reader,
        ReaderAutoscrollTapShield(
          listenables: <Listenable>[_tiltAutoScroll, ?_macAutoScroll],
          isScrolling: () =>
              _tiltAutoScroll.isActive ||
              (_macAutoScroll?.isPixelScrolling ?? false),
          onStop: _stopReaderAutoscroll,
          bottomInset: audioEnabled
              ? 120 + (stackSpeed ? 24 + scaledLabelSize * 1.5 : 0)
              : kBottomNavigationBarHeight,
        ),
      ],
    );
    if (!_usesMacAutoscroll) return guardedReader;
    return Focus(
      focusNode: _readerFocusNode,
      autofocus: true,
      onKeyEvent: (node, event) => handleMacReaderAutoscrollKeyEvent(
        event: event,
        readerFocusNode: node,
        controller: _macAutoScroll!,
        suspended: _readerShortcutsSuspended || _fullInterlinear,
      ),
      child: guardedReader,
    );
  }

  void _decreaseFont() {
    setState(() {
      _fontScale = (_fontScale - _fontStep).clamp(_minFontScale, _maxFontScale);
    });
    _referencePickerFontScale.value = _fontScale;
    AppSettingsService.instance.saveViewerFontScale(_fontScale);
  }

  void _increaseFont() {
    setState(() {
      _fontScale = (_fontScale + _fontStep).clamp(_minFontScale, _maxFontScale);
    });
    _referencePickerFontScale.value = _fontScale;
    AppSettingsService.instance.saveViewerFontScale(_fontScale);
  }

  void _toggleThemeMode() {
    final next = widget.themeMode == AppThemeMode.night
        ? AppThemeMode.sepia
        : AppThemeMode.night;
    widget.onThemeChanged(next);
  }

  void _toggleInterlinearMode() {
    _stopReaderAutoscroll();
    final next = !_interlinearEnabled;
    setState(() {
      _interlinearEnabled = next;
      if (!next) {
        _selectedMappedBlockId = null;
        _selectedMappedTokenIndex = null;
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _watchReaderRoute) {
      appRouteObserver.unsubscribe(this);
      _watchReaderRoute = route;
      appRouteObserver.subscribe(this, route);
      WatchLibraryReaderNavigation.registerBible(this, _showWatchBible);
    }
  }

  Future<bool> _showWatchBible() async {
    if (!mounted || !(_watchReaderRoute?.isActive ?? false)) return false;
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route == _watchReaderRoute);
    _watchBibleVisible();
    return true;
  }

  void _watchBibleVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (_watchReaderRoute?.isCurrent ?? false)) {
        unawaited(
          WatchLibraryCatalog.visibleReader(
            'bible',
          ).then((_) => _publishWatchState()),
        );
      }
    });
  }

  @override
  void didPush() => _watchBibleVisible();
  @override
  void didPopNext() {
    _watchBibleVisible();
    if (mounted) setState(() => _highlightRefreshTick++);
  }

  Future<void> _reloadStudyNotes() async {
    final request = ++_studyNoteRequest;
    try {
      final saved = await JournalRepository.instance.activeStudyLocations(
        'verse:',
      );
      if (mounted &&
          request == _studyNoteRequest &&
          !setEquals(saved, _studyNoteLocations)) {
        setState(() => _studyNoteLocations = saved);
      }
    } catch (error) {
      debugPrint('Could not load Journal verse links: $error');
    }
  }

  @override
  void dispose() {
    JournalRepository.instance.studyLocationsChanged.removeListener(
      _reloadStudyNotes,
    );
    appRouteObserver.unsubscribe(this);
    WatchLibraryReaderNavigation.unregisterBible(this);
    WatchPlaybackHandoff.unregister(this);
    unawaited(_watchRemote.detach());
    WidgetsBinding.instance.removeObserver(this);
    _speechTilt?.dispose();
    _narrationMedia?.dispose();
    _macAutoScroll
      ?..removeListener(_onMacAutoscrollChanged)
      ..dispose();
    _tiltAutoScroll
      ..removeListener(_onTiltAutoScrollChanged)
      ..dispose();
    _readerFocusNode.dispose();
    _referencePickerFontScale.dispose();
    _liveVisibleLocation.dispose();
    _kokoroNarrator.dispose();
    _bundledNarrator?.dispose();
    _locationPersistence.dispose();
    super.dispose();
  }

  void _onTiltAutoScrollChanged() {
    _updateAutoscrollPersistenceSuspension();
  }

  void _updateAutoscrollPersistenceSuspension() {
    final active =
        _tiltAutoScroll.isActive || (_macAutoScroll?.isActive ?? false);
    if (active == _wasTiltAutoScrollActive) return;
    _wasTiltAutoScrollActive = active;
    _locationPersistence.setSuspended(active);
    if (!active) {
      unawaited(_locationPersistence.resumeAndFlush());
    }
  }

  void _onMacAutoscrollChanged() {
    final controller = _macAutoScroll;
    if (!mounted || controller == null) return;
    if (!controller.isNarrationPlaying) _watchPlaybackReady = false;
    _publishWatchState();
    if (_lastAudioEnabled != controller.audioEnabled) {
      setState(() => _lastAudioEnabled = controller.audioEnabled);
    }
    _updateAutoscrollPersistenceSuspension();
    if (_usesBundledBibleAudio) {
      unawaited(_bundledNarrator!.setRate(controller.speechRate));
      unawaited(_syncBundledNarration());
    } else {
      _syncKokoroNarration();
    }
    if (controller.statusRevision == _lastMacAutoscrollStatusRevision) return;
    _lastMacAutoscrollStatusRevision = controller.statusRevision;
    unawaited(
      AppSettingsService.instance.saveMacAutoscrollPreferences(
        MacAutoscrollPreferences(
          baseSpeed: controller.baseSpeed,
          lastNonzeroStep: controller.lastNonzeroStep,
          maximumStep: controller.maximumStep,
          statusBannerMode: controller.statusBannerMode,
          audioEnabled: controller.audioEnabled,
          speechRate: controller.speechRate,
          announceChapter: controller.announceChapter,
          announceVerseNumbers: controller.announceVerseNumbers,
        ),
      ),
    );
  }

  void _onLiveVerseChanged() {
    _publishWatchState();
    if (!_narrationRunning) {
      if (_usesBundledBibleAudio) {
        unawaited(_syncBundledNarration());
      } else {
        unawaited(_syncKokoroNarration());
      }
    }
  }

  bool _narrationIsCurrent(int session) =>
      mounted &&
      session == _narrationSession &&
      (_macAutoScroll?.isNarrationMode ?? false) &&
      (_macAutoScroll?.isScrolling ?? false);

  void _narrationFailed(String message) {
    NarrationDiagnostics.log('bible narration FAILED: $message');
    if (!mounted) return;
    _macAutoScroll?.stopForManualInteraction();
    setState(() => _feedbackMessage = 'Speech stopped: $message');
  }

  Future<void> _syncBundledNarration() async {
    if (_bundledSkipInProgress) return;
    final controller = _macAutoScroll;
    final narrator = _bundledNarrator;
    if (controller == null || narrator == null) return;
    debugPrint(
      'Qwen reader sync mode=${controller.isNarrationMode} scrolling=${controller.isScrolling} running=$_narrationRunning location=${_liveVisibleLocation.value?.bookNumber}:${_liveVisibleLocation.value?.chapter}:${_liveVisibleLocation.value?.verse}',
    );
    if (!controller.isNarrationMode || !controller.isScrolling) {
      _watchPlaybackReady = false;
      _publishWatchState();
      if (_narrationRunning) {
        ++_narrationSession;
        setState(() => _narrationRunning = false);
        await narrator.pause();
      }
      return;
    }
    if (_narrationRunning) return;
    _watchPlaybackReady = false;
    _publishWatchState();
    // The header's resolved verse gives a pending explicit navigation priority
    // until the viewport reaches it. Using the old centered verse first can
    // start audio in the previous chapter while the header shows the new one.
    final location =
        _liveVisibleLocation.narrationStart ??
        (_anchorBlockId == null
            ? null
            : BibleVisibleLocation(
                blockId: _anchorBlockId!,
                bookNumber: _bookNumber,
                chapter: _chapter,
                verse: _verse,
              ));
    if (location == null) {
      debugPrint('Qwen reader has no visible verse; playback not started');
      return;
    }
    final session = ++_narrationSession;
    setState(() {
      _narrationRunning = true;
      _spokenBundledLocation = location;
    });
    try {
      await WatchLibraryCatalog.pauseNative();
      await _loopAnnouncementsReady;
      if (!_narrationIsCurrent(session)) return;
      await narrator.setRate(controller.speechRate);
      debugPrint(
        'Qwen reader rate set; current=${_narrationIsCurrent(session)} session=$session',
      );
      if (!_narrationIsCurrent(session)) return;
      final target = _bibleLoopTarget;
      if (_bibleLoopMode != _BibleLoopMode.off &&
          (target == null ||
              target.bookNumber != location.bookNumber ||
              (_bibleLoopMode != _BibleLoopMode.book &&
                  target.chapter != location.chapter) ||
              (_bibleLoopMode == _BibleLoopMode.verse &&
                  target.verse != location.verse))) {
        setState(() => _bibleLoopTarget = location);
      }
      final current = narrator.current;
      if (current?.book == location.bookNumber &&
          current?.chapter == location.chapter) {
        if (_bibleLoopMode == _BibleLoopMode.verse) {
          await narrator.setLoopForCurrent(verse: _bibleLoopTarget!.verse);
        } else if (_bibleLoopMode == _BibleLoopMode.chapter) {
          await narrator.setLoopForCurrent(chapter: true);
        } else {
          await narrator.setLoopForCurrent();
        }

        if (current!.verseForPosition(narrator.position) != location.verse) {
          await narrator.seekToVerse(location.verse);
        }
        await narrator.resume();
      } else {
        await narrator.playChapter(
          location.bookNumber,
          location.chapter,
          startVerse: location.verse,
          repeatVerse: _bibleLoopMode == _BibleLoopMode.verse
              ? _bibleLoopTarget?.verse
              : null,
          repeatChapter: _bibleLoopMode == _BibleLoopMode.chapter,
          announcements: _loopAnnouncements,
        );
        debugPrint(
          'Qwen reader started chapter ${location.bookNumber}:${location.chapter}',
        );
      }
      if (_narrationIsCurrent(session)) {
        _watchPlaybackReady = true;
        _publishWatchState();
      }
    } catch (error) {
      _watchPlaybackReady = false;
      _publishWatchState();
      debugPrint('Qwen reader failed: $error');
      if (_narrationIsCurrent(session)) _narrationFailed(error.toString());
    }
  }

  void _followBundledSegment(BundledChapter chapter, int firstVerse) {
    if (_bundledSkipInProgress) return;
    final session = _narrationSession;
    if (!_narrationRunning || !_narrationIsCurrent(session)) return;
    unawaited(() async {
      final id = await StudyBibleDatabase.instance.loadBlockIdForVerse(
        bookNumber: chapter.book,
        chapter: chapter.chapter,
        verse: firstVerse,
      );
      if (id != null &&
          !_bundledSkipInProgress &&
          _narrationRunning &&
          _narrationIsCurrent(session)) {
        setState(() {
          _spokenBundledLocation = BibleVisibleLocation(
            blockId: id,
            bookNumber: chapter.book,
            chapter: chapter.chapter,
            verse: firstVerse,
          );
        });
        unawaited(_publishWatchState());
        if ((_bookNumber != chapter.book ||
            _chapter != chapter.chapter ||
            _verse != firstVerse)) {
          await _navigateToBlockId(id, recordHistory: false);
        }
      }
    }());
  }

  void _advanceBundledChapter() {
    if (_bundledSkipInProgress) return;
    if (!_narrationRunning || !mounted) return;
    final narrator = _bundledNarrator;
    final current = narrator?.current;
    final target = _bibleLoopTarget;
    if (narrator != null &&
        current != null &&
        target != null &&
        current.book == target.bookNumber &&
        current.chapter == target.chapter &&
        (_bibleLoopMode == _BibleLoopMode.verse ||
            _bibleLoopMode == _BibleLoopMode.chapter)) {
      unawaited(
        narrator.playChapter(
          current.book,
          current.chapter,
          startVerse: _bibleLoopMode == _BibleLoopMode.verse ? target.verse : 1,
          repeatVerse: _bibleLoopMode == _BibleLoopMode.verse
              ? target.verse
              : null,
          repeatChapter: _bibleLoopMode == _BibleLoopMode.chapter,
          announcements: _loopAnnouncements,
        ),
      );
      return;
    }
    unawaited(_moveBundledChapter(1));
  }

  Future<void> _moveBundledChapter(int direction) async {
    final session = _narrationSession;
    final narrator = _bundledNarrator;
    if (narrator == null) return;
    final current = narrator.current;
    final book = current?.book ?? _bookNumber;
    final chapter = current?.chapter ?? _chapter;
    try {
      var next = await narrator.adjacentChapter(book, chapter, direction);
      if (direction > 0 &&
          _bibleLoopMode == _BibleLoopMode.book &&
          bundledBookShouldWrap(
            currentBook: book,
            adjacentBook: next?.book,
            loopBook: _bibleLoopTarget?.bookNumber,
          )) {
        next = await narrator.chapter(book, 1);
      }
      if (next == null) {
        _macAutoScroll?.stopForManualInteraction();
        return;
      }
      final selectedChapter = next;
      final block = await StudyBibleDatabase.instance.loadBlockIdForVerse(
        bookNumber: selectedChapter.book,
        chapter: selectedChapter.chapter,
        verse: 1,
      );
      if (block == null ||
          !mounted ||
          _bundledSkipInProgress ||
          session != _narrationSession) {
        return;
      }
      setState(() {
        _spokenBundledLocation = BibleVisibleLocation(
          blockId: block,
          bookNumber: selectedChapter.book,
          chapter: selectedChapter.chapter,
          verse: 1,
        );
      });
      unawaited(_publishWatchState());
      await _navigateToBlockId(block, recordHistory: false);
      if (!mounted || _bundledSkipInProgress || session != _narrationSession) {
        return;
      }
      await narrator.playChapter(
        selectedChapter.book,
        selectedChapter.chapter,
        repeatChapter:
            _bibleLoopMode == _BibleLoopMode.chapter &&
            _bibleLoopTarget?.bookNumber == selectedChapter.book &&
            _bibleLoopTarget?.chapter == selectedChapter.chapter,
        announcements: _loopAnnouncements,
      );
    } catch (error) {
      _narrationFailed(error.toString());
    }
  }

  Future<void> _syncKokoroNarration() async {
    final controller = _macAutoScroll;
    if (controller == null ||
        !controller.isNarrationMode ||
        !controller.isScrolling) {
      if (_narrationRunning) {
        _narrationRunning = false;
        ++_narrationSession;
        await _kokoroNarrator.stop();
      }
      return;
    }
    if (_narrationRunning) return;
    final location = _liveVisibleLocation.value;
    if (location == null) return;
    _narrationRunning = true;
    _narrationPrimed = false;
    final session = ++_narrationSession;
    try {
      await _pronunciationsReady;
      final sharedRules = await AppSettingsService.instance.loadRawSetting(
        'narration_pronunciations_v1',
      );
      _kokoroNarrator.pronunciationCorrections = decodeNarrationPronunciations(
        sharedRules,
      );
      if (!_narrationIsCurrent(session)) return;
      await _speakNarrationBlock(
        location.blockId,
        session,
        announceChapter: true,
      );
    } catch (error) {
      if (_narrationIsCurrent(session)) _narrationFailed(error.toString());
    }
  }

  String _narrationText(VerseLine line, {required bool announceChapter}) {
    final controller = _macAutoScroll!;
    return [
      if (announceChapter && controller.announceChapter)
        '${_bookNames[line.bookNumber] ?? 'Book ${line.bookNumber}'} ${line.chapter}.',
      if (controller.announceVerseNumbers) 'Verse ${line.verse}.',
      line.text,
    ].join(' ');
  }

  Future<void> _speakNarrationBlock(
    int blockId,
    int session, {
    required bool announceChapter,
  }) async {
    await _viewerData.ensureWindow(blockId);
    if (!_narrationIsCurrent(session)) return;
    final line = _viewerData.getBlock(blockId);
    if (line == null || line.text.trim().isEmpty) {
      _narrationFailed('No verse text is available at this position.');
      return;
    }
    // Deep priming pays off only with the screen on. Resumed from the lock
    // screen, speak the first verse at once and buffer behind it.
    if (NarrationMediaSession.instance.backgrounded.value) {
      _narrationPrimed = true;
    }
    if (Platform.isIOS && !_narrationPrimed) {
      await _kokoroNarrator.prepare(
        blockId: blockId,
        text: _narrationText(line, announceChapter: announceChapter),
        speed: _macAutoScroll!.speechRate,
      );
      if (!_narrationIsCurrent(session)) return;
      await _prefetchBibleVerses(blockId, session);
      if (!_narrationIsCurrent(session)) return;
      _narrationPrimed = true;
    }
    _narrationBlockId = blockId;
    setState(() {
      _selectedBlockId = blockId;
      _bookNumber = line.bookNumber;
      _chapter = line.chapter;
      _verse = line.verse;
    });
    _liveVisibleLocation.updateSelected(
      BibleVisibleLocation(
        blockId: blockId,
        bookNumber: line.bookNumber,
        chapter: line.chapter,
        verse: line.verse,
      ),
    );
    await _kokoroNarrator.speak(
      verseKey: '$session-$blockId',
      blockId: blockId,
      text: _narrationText(line, announceChapter: announceChapter),
      speed: _macAutoScroll!.speechRate,
    );
    if (!_narrationIsCurrent(session)) return;
    unawaited(_prefetchBibleVerses(blockId, session));
  }

  Future<void> _prefetchBibleVerses(int blockId, int session) async {
    try {
      final count = KokoroMacTestNarrator.prefetchAhead();
      for (var offset = 1; offset <= count; offset++) {
        if (!_narrationIsCurrent(session)) return;
        final id = blockId + offset;
        if (id > _viewerData.maxBlockId) return;
        await _viewerData.ensureWindow(id);
        if (!_narrationIsCurrent(session)) return;
        final next = _viewerData.getBlock(id);
        final previous = _viewerData.getBlock(id - 1);
        if (next == null) return;
        await _kokoroNarrator.prepare(
          blockId: id,
          text: _narrationText(
            next,
            announceChapter:
                previous == null ||
                previous.chapter != next.chapter ||
                previous.bookNumber != next.bookNumber,
          ),
          speed: _macAutoScroll!.speechRate,
        );
      }
    } catch (error) {
      debugPrint('Speech prefetch failed: $error');
    }
  }

  void _advanceNarration() {
    final session = _narrationSession;
    final currentId = _narrationBlockId;
    if (!_narrationRunning ||
        !_narrationIsCurrent(session) ||
        currentId == null) {
      return;
    }
    if (currentId >= _viewerData.maxBlockId) {
      _macAutoScroll?.stopForManualInteraction();
      return;
    }
    final current = _viewerData.getBlock(currentId);
    final next = _viewerData.getBlock(currentId + 1);
    unawaited(
      _speakNarrationBlock(
        currentId + 1,
        session,
        announceChapter:
            next == null ||
            next.chapter != current?.chapter ||
            next.bookNumber != current?.bookNumber,
      ).catchError((Object error) {
        if (_narrationIsCurrent(session)) _narrationFailed(error.toString());
      }),
    );
  }

  /// Lock screen next/previous: jumps narration by whole verses.
  Future<void> _skipNarration(int delta) async {
    if (_usesBundledBibleAudio) {
      await _moveBundledChapter(delta < 0 ? -1 : 1);
      return;
    }
    final current = _narrationBlockId;
    if (!_narrationRunning || current == null) return;
    final target = current + delta;
    if (target < 1 || target > _viewerData.maxBlockId) return;
    _narrationBlockId = target;
    final session = ++_narrationSession;
    await _kokoroNarrator.stop();
    if (!_narrationIsCurrent(session)) return;
    try {
      await _speakNarrationBlock(target, session, announceChapter: true);
    } catch (error) {
      if (_narrationIsCurrent(session)) _narrationFailed(error.toString());
    }
  }

  Future<void> _openBibleAudioSettings() async {
    final controller = _macAutoScroll;
    if (controller == null) return;
    await Future.wait([_audioPreferencesReady, _loopAnnouncementsReady]);
    if (!mounted) return;
    var openPronunciations = false;
    _readerShortcutsSuspended = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => BibleAudioSettings(
          controller: controller,
          onDiagnosticReport: Platform.isAndroid && _bundledNarrator != null
              ? () => _bundledNarrator!.diagnosticReport(
                  audioEnabled: controller.audioEnabled,
                )
              : null,
          announcements: _usesBundledBibleAudio ? _loopAnnouncements : null,
          onPreferencesChanged: (preferences) => unawaited(
            AppSettingsService.instance.saveMacAutoscrollPreferences(
              preferences,
            ),
          ),
          onAnnouncementChanged: (unit, enabled) {
            setState(() {
              _loopAnnouncements = _loopAnnouncements.withValue(unit, enabled);
            });
            unawaited(_applyLoopAnnouncementSwitch(unit, enabled));
          },
          onPronunciations: () => openPronunciations = true,
        ),
      );
    } finally {
      _readerShortcutsSuspended = false;
      if (mounted) _readerFocusNode.requestFocus();
    }
    if (mounted && openPronunciations) await _openPronunciations();
  }

  Future<void> _openPronunciations() async {
    _macAutoScroll?.stopForManualInteraction();
    await _kokoroNarrator.stop();
    await _pronunciationsReady;
    if (!mounted) return;
    _readerShortcutsSuspended = true;
    final original = Map<String, String>.of(
      _kokoroNarrator.pronunciationCorrections,
    );
    var saved = false;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PronunciationEditor(
        initial: original,
        onPreview: (text, rules) async {
          await _kokoroNarrator.stop();
          _kokoroNarrator.pronunciationCorrections = rules;
          await _kokoroNarrator.speak(
            verseKey: 'preview-${DateTime.now().microsecondsSinceEpoch}',
            preferDictionary: false,
            text: text,
            speed: _macAutoScroll?.speechRate ?? 1,
          );
        },
        onStopPreview: _kokoroNarrator.stop,
        onSave: (rules) async {
          await AppSettingsService.instance.saveRawSetting(
            'narration_pronunciations_v1',
            encodeNarrationPronunciations(rules),
          );
          _kokoroNarrator.pronunciationCorrections = Map.of(rules);
          saved = true;
        },
      ),
    );
    await _kokoroNarrator.stop();
    if (!saved) _kokoroNarrator.pronunciationCorrections = original;
    _readerShortcutsSuspended = false;
    if (mounted) _readerFocusNode.requestFocus();
  }

  Widget _speechControls() => ListenableBuilder(
    listenable: _macAutoScroll!,
    builder: (context, _) {
      final controller = _macAutoScroll!;
      if (_usesBundledBibleAudio) return _bundledSpeechControls(controller);
      return Align(
        alignment: Alignment.centerLeft,
        child: ReaderNarrationButton(
          controller: controller,
          playLabel: 'Play Bible',
          onLongPress: _openBibleAudioSettings,
          audioOffHint:
              'Audio is off. Open Bible Audio Settings in the gear menu.',
          onChanged: _readerFocusNode.requestFocus,
        ),
      );
    },
  );

  BibleVisibleLocation? get _activePlaybackLocation =>
      _narrationRunning && _usesBundledBibleAudio ? _spokenBundledLocation : null;

  BibleVisibleLocation? _bundledHeaderLocation() {
    final visible = resolveBibleActiveLocation(
      visibleLocation: _liveVisibleLocation.value,
      playbackLocation: _activePlaybackLocation,
    );
    if (visible != null) return visible;
    final blockId = _anchorBlockId;
    if (blockId == null) return null;
    return BibleVisibleLocation(
      blockId: blockId,
      bookNumber: _bookNumber,
      chapter: _chapter,
      verse: _verse,
    );
  }

  Future<void> _publishWatchState() async {
    if (!Platform.isIOS || !mounted) return;
    final location = _bundledHeaderLocation();
    if (location == null) return;
    final book =
        _bookNames[location.bookNumber] ?? 'Book ${location.bookNumber}';
    await _watchRemote.publish(
      readerVisible: _watchReaderRoute?.isCurrent ?? false,
      book: location.bookNumber,
      chapter: location.chapter,
      verse: location.verse,
      title: '$book ${location.chapter}:${location.verse}',
      loop: _bibleLoopMode.name,
      lastLoop: _lastBibleLoopMode.name,
      playing:
          (_macAutoScroll?.isNarrationPlaying ?? false) && _watchPlaybackReady,
      pending:
          (_macAutoScroll?.isNarrationPlaying ?? false) && !_watchPlaybackReady,
      loopTargetBook: (_bibleLoopTarget ?? location).bookNumber,
      loopTargetChapter: (_bibleLoopTarget ?? location).chapter,
      loopTargetVerse: (_bibleLoopTarget ?? location).verse,
    );
  }

  /// The native Watch fallback owns the recording until the reader is ready
  /// at the same verse. Stop that player before starting Dart playback so the
  /// two engines never speak over each other.
  Future<void> _adoptNativeWatchPlayback() async {
    final snapshot = _nativeWatchPlayback;
    if (!mounted ||
        !_viewerReady ||
        snapshot == null ||
        _watchHandoffInProgress) {
      return;
    }
    _watchHandoffInProgress = true;
    try {
      final book = snapshot['book'] as int?;
      final chapter = snapshot['chapter'] as int?;
      final verse = snapshot['verse'] as int?;
      if (book == null || chapter == null || verse == null) return;
      final db = StudyBibleDatabase.instance;
      final blockId = await db.loadBlockIdForVerse(
        bookNumber: book,
        chapter: chapter,
        verse: verse,
      );
      if (blockId == null || !mounted) return;
      await _navigateToBlockId(blockId, recordHistory: false);
      if (!mounted ||
          _bookNumber != book ||
          _chapter != chapter ||
          _verse != verse) {
        return;
      }
      // The fallback may have advanced a verse while the reader loaded.
      final finalState = await _watchRemote.handoffNative();
      if (finalState == null || !mounted) return;
      final finalBook = finalState['book'] as int? ?? book;
      final finalChapter = finalState['chapter'] as int? ?? chapter;
      final finalVerse = finalState['verse'] as int? ?? verse;
      if (finalBook != book || finalChapter != chapter || finalVerse != verse) {
        final currentBlock = await db.loadBlockIdForVerse(
          bookNumber: finalBook,
          chapter: finalChapter,
          verse: finalVerse,
        );
        if (currentBlock == null || !mounted) {
          throw StateError(
            'Watch playback position is unavailable in the Bible text',
          );
        }
        await _navigateToBlockId(currentBlock, recordHistory: false);
      }
      final mode = switch (finalState['loop']) {
        'verse' => _BibleLoopMode.verse,
        'chapter' => _BibleLoopMode.chapter,
        'book' => _BibleLoopMode.book,
        _ => _BibleLoopMode.off,
      };
      BibleVisibleLocation? target;
      if (mode != _BibleLoopMode.off) {
        final targetBook = finalState['loopTargetBook'] as int? ?? finalBook;
        final targetChapter =
            finalState['loopTargetChapter'] as int? ?? finalChapter;
        final targetVerse = finalState['loopTargetVerse'] as int? ?? finalVerse;
        final targetId = await db.loadBlockIdForVerse(
          bookNumber: targetBook,
          chapter: targetChapter,
          verse: targetVerse,
        );
        if (targetId != null) {
          target = BibleVisibleLocation(
            blockId: targetId,
            bookNumber: targetBook,
            chapter: targetChapter,
            verse: targetVerse,
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _bibleLoopMode = target == null ? _BibleLoopMode.off : mode;
        _bibleLoopTarget = target;
        _lastBibleLoopMode = switch (finalState['lastLoop']) {
          'verse' => _BibleLoopMode.verse,
          'book' => _BibleLoopMode.book,
          _ => _BibleLoopMode.chapter,
        };
      });
      _nativeWatchPlayback = null;
      if (finalState['resumePlayback'] == true) {
        await _handleWatchCommand('start');
      } else {
        await _publishWatchState();
      }
    } catch (error) {
      debugPrint('Watch playback handoff failed: $error');
      if (mounted) {
        setState(
          () => _feedbackMessage = 'Watch playback handoff stopped: $error',
        );
      }
    } finally {
      _watchHandoffInProgress = false;
    }
  }

  Future<void> _handleWatchCommand(String command) async {
    if (!mounted || !Platform.isIOS) throw StateError('Reader unavailable');
    final controller = _macAutoScroll;
    if (controller == null) throw StateError('Reader audio unavailable');
    if (command.startsWith('next:') || command.startsWith('previous:')) {
      final parts = command.split(':');
      final scope = _BibleLoopMode.values.firstWhere(
        (mode) => mode.name == parts.last,
      );
      await _skipBundledBible(parts.first == 'next', navigationScope: scope);
      await _publishWatchState();
      return;
    }
    if (command.startsWith('book:') ||
        command.startsWith('chapter:') ||
        command.startsWith('verse:')) {
      final parts = command.split(':');
      final number = int.tryParse(parts.last);
      if (number == null || number < 1) throw StateError('Invalid passage');
      final book = parts.first == 'book' ? number : _bookNumber;
      final chapter = parts.first == 'chapter'
          ? number
          : (parts.first == 'verse' ? _chapter : 1);
      final verse = parts.first == 'verse' ? number : 1;
      if (book < 1 || book > 66) throw StateError('Invalid book');
      final block = await StudyBibleDatabase.instance.loadBlockIdForVerse(
        bookNumber: book,
        chapter: chapter,
        verse: verse,
      );
      if (block == null) throw StateError('Book is unavailable');
      controller.setSignedStep(0);
      await _bundledNarrator?.pause();
      await _navigateToBlockId(block, recordHistory: true);
      await _setWatchLoop(_bibleLoopMode);
      await _publishWatchState();
      return;
    }
    switch (command) {
      case 'start':
        if (!controller.audioEnabled) {
          controller.updatePreferences(
            MacAutoscrollPreferences(
              baseSpeed: controller.baseSpeed,
              lastNonzeroStep: controller.lastNonzeroStep,
              maximumStep: controller.maximumStep,
              statusBannerMode: controller.statusBannerMode,
              audioEnabled: true,
              announceChapter: controller.announceChapter,
              announceVerseNumbers: controller.announceVerseNumbers,
              speechRate: controller.speechRate,
            ),
          );
        }
        controller.startNarration();
      case 'stop':
      case 'pause':
        controller.setSignedStep(
          0,
        ); // Keep the current verse and audio position.
      case 'toggle':
        if (controller.isNarrationPlaying) {
          controller.setSignedStep(0);
        } else {
          await _handleWatchCommand('start');
        }
      case 'next':
        await _skipBundledBible(true);
      case 'previous':
        await _skipBundledBible(false);
      case 'loop:off':
        await _setWatchLoop(_BibleLoopMode.off);
      case 'loop:book':
        await _setWatchLoop(_BibleLoopMode.book);
      case 'loop:chapter':
        await _setWatchLoop(_BibleLoopMode.chapter);
      case 'loop:verse':
        await _setWatchLoop(_BibleLoopMode.verse);
      default:
        throw StateError('Unsupported Watch command');
    }
    await _publishWatchState();
  }

  /// Changing a Watch loop setting does not start or stop the recording.
  /// Selection is anchored to the same visible reference as the phone picker.
  Future<void> _setWatchLoop(_BibleLoopMode mode) async {
    final narrator = _bundledNarrator;
    if (narrator == null) throw StateError('Bible recording is unavailable');
    if (mode == _BibleLoopMode.off) {
      await narrator.setLoopForCurrent();
      if (!mounted) throw StateError('Reader closed before loop changed');
      setState(() {
        _bibleLoopMode = _BibleLoopMode.off;
        _bibleLoopTarget = null;
      });
      return;
    }
    final target = _bundledHeaderLocation();
    if (target == null) throw StateError('Open a Bible verse first');
    final current = narrator.current;
    if (current?.book == target.bookNumber &&
        current?.chapter == target.chapter) {
      await narrator.setLoopForCurrent(
        verse: mode == _BibleLoopMode.verse ? target.verse : null,
        chapter: mode == _BibleLoopMode.chapter,
      );
    }
    if (!mounted) throw StateError('Reader closed before loop changed');
    setState(() {
      _lastBibleLoopMode = mode;
      _bibleLoopMode = mode;
      _bibleLoopTarget = target;
    });
  }

  Future<void> _toggleBundledLoop() async {
    final narrator = _bundledNarrator;
    if (narrator == null) return;
    if (_bibleLoopMode != _BibleLoopMode.off) {
      setState(() {
        _bibleLoopMode = _BibleLoopMode.off;
        _bibleLoopTarget = null;
      });
      _publishWatchState();
      try {
        await narrator.setLoopForCurrent();
      } catch (error) {
        _narrationFailed(error.toString());
      }
      return;
    }
    await _activateBundledLoop(_lastBibleLoopMode);
  }

  Future<void> _chooseBundledLoop() async {
    await _loopAnnouncementsReady;
    if (!mounted) return;
    final target = _bundledHeaderLocation();
    if (target == null) return;
    final bookName =
        _bookNames[target.bookNumber] ?? 'Book ${target.bookNumber}';
    final unit = await showModalBottomSheet<BibleLoopUnit>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BibleLoopPicker(
        bookName: bookName,
        chapter: target.chapter,
        verse: target.verse,
        selectedLoop: switch (_bibleLoopMode) {
          _BibleLoopMode.book => BibleLoopUnit.book,
          _BibleLoopMode.chapter => BibleLoopUnit.chapter,
          _BibleLoopMode.verse => BibleLoopUnit.verse,
          _BibleLoopMode.off => null,
        },
        selectedTargetLabel: _bundledLoopTargetLabel(),
        showAnnouncements: false,
        announcements: _loopAnnouncements,
        onAnnouncementChanged: (unit, enabled) {
          setState(() {
            _loopAnnouncements = _loopAnnouncements.withValue(unit, enabled);
          });
          unawaited(_applyLoopAnnouncementSwitch(unit, enabled));
        },
      ),
    );
    if (unit == null || !mounted) return;
    final choice = switch (unit) {
      BibleLoopUnit.book => _BibleLoopMode.book,
      BibleLoopUnit.chapter => _BibleLoopMode.chapter,
      BibleLoopUnit.verse => _BibleLoopMode.verse,
    };
    _lastBibleLoopMode = choice;
    await _activateBundledLoop(choice);
  }

  Future<void> _applyLoopAnnouncementSwitch(
    BibleLoopUnit unit,
    bool enabled,
  ) async {
    try {
      await _loopAnnouncementStore.save(unit, enabled);
      await _bundledNarrator?.setAnnouncementsForCurrent(_loopAnnouncements);
    } catch (error) {
      if (!mounted) return;
      setState(() => _feedbackMessage = 'Announcement could not start: $error');
    }
  }

  String _bundledLoopTargetLabel() {
    final target = _bibleLoopTarget;
    final unit = target == null
        ? null
        : switch (_bibleLoopMode) {
            _BibleLoopMode.book => BibleLoopUnit.book,
            _BibleLoopMode.chapter => BibleLoopUnit.chapter,
            _BibleLoopMode.verse => BibleLoopUnit.verse,
            _BibleLoopMode.off => null,
          };
    return bibleLoopTargetLabel(
      unit,
      bookName: target == null
          ? ''
          : (_bookNames[target.bookNumber] ?? 'Book ${target.bookNumber}'),
      chapter: target?.chapter ?? 0,
      verse: target?.verse ?? 0,
    );
  }

  Future<void> _activateBundledLoop(_BibleLoopMode choice) async {
    final narrator = _bundledNarrator;
    if (narrator == null || choice == _BibleLoopMode.off) return;
    final target = _bundledHeaderLocation();
    if (target == null) return;
    setState(() {
      _bibleLoopMode = choice;
      _bibleLoopTarget = target;
    });
    _publishWatchState();
    final current = narrator.current;
    if (current?.book != target.bookNumber ||
        current?.chapter != target.chapter) {
      return;
    }
    try {
      await narrator.setLoopForCurrent(
        verse: choice == _BibleLoopMode.verse ? target.verse : null,
        chapter: choice == _BibleLoopMode.chapter,
        restart: choice == _BibleLoopMode.verse,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _bibleLoopMode = _BibleLoopMode.off;
        _bibleLoopTarget = null;
      });
      _narrationFailed(error.toString());
    }
  }

  Future<void> _skipBundledBible(
    bool forward, {
    _BibleLoopMode? navigationScope,
  }) async {
    // Idle navigation must not pause, seek, or require an audio player.
    if (!(_macAutoScroll?.isNarrationPlaying ?? false)) {
      await _skipReaderChapter(forward);
      return;
    }
    final controller = _macAutoScroll;
    final narrator = _bundledNarrator;
    if (_bundledSkipInProgress || controller == null || narrator == null) {
      return;
    }
    final current =
        navigationScope != null || _bibleLoopMode == _BibleLoopMode.off
        ? _bundledHeaderLocation()
        : (_bibleLoopTarget ?? _bundledHeaderLocation());
    if (current == null) return;
    final wasPlaying = controller.isNarrationPlaying;
    setState(() => _bundledSkipInProgress = true);
    try {
      final target = await loadBiblePlaybackSkipTarget(
        await StudyBibleDatabase.instance.bible,
        current: current,
        loop: switch (navigationScope ?? _bibleLoopMode) {
          _BibleLoopMode.off => null,
          _BibleLoopMode.verse => BibleLoopUnit.verse,
          _BibleLoopMode.chapter => BibleLoopUnit.chapter,
          _BibleLoopMode.book => BibleLoopUnit.book,
        },
        forward: forward,
      );
      if (target == null || !mounted) return;
      controller.stopWithoutNotification();
      _narrationRunning = false;
      ++_narrationSession;
      await narrator.pause();
      if (!mounted) return;
      setState(() {
        _spokenBundledLocation = target;
        if (_bibleLoopMode != _BibleLoopMode.off) _bibleLoopTarget = target;
      });
      await _navigateToBlockId(target.blockId, recordHistory: true);
      if (!mounted) return;
      // Restore the transport state only after the destination and loop agree.
      _bundledSkipInProgress = false;
      if (wasPlaying) controller.setSignedStep(1);
    } catch (error) {
      if (mounted) _narrationFailed(error.toString());
    } finally {
      if (mounted) setState(() => _bundledSkipInProgress = false);
    }
  }

  String _bundledSkipLabel(bool forward) {
    final unit = bibleNavigationUnit(
      audioPlaying: _macAutoScroll?.isNarrationPlaying ?? false,
      loop: switch (_bibleLoopMode) {
        _BibleLoopMode.book => BibleLoopUnit.book,
        _BibleLoopMode.chapter => BibleLoopUnit.chapter,
        _BibleLoopMode.verse => BibleLoopUnit.verse,
        _BibleLoopMode.off => null,
      },
    ).name;
    return '${forward ? 'Next' : 'Previous'} $unit';
  }

  bool _bibleSpeedFitsInline(BuildContext context) {
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.viewPaddingOf(context).horizontal;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    // Leave the same room on either side of Speed so it stays centered.
    return width >= 540 + (scale - 1).clamp(0, 3) * 250;
  }

  Widget _bundledSpeechControls(MacReaderAutoScrollController controller) {
    final inlineSpeed = _bibleSpeedFitsInline(context);
    final speed = controller.audioEnabled
        ? ReadingSpeedButton(
            speed: controller.speechRate,
            rates: _bibleSpeechRates,
            onChanged: controller.setSpeechRate,
          )
        : null;
    final loop = BibleLoopControl(
      active: _bibleLoopMode != _BibleLoopMode.off,
      onTap: () => unawaited(_toggleBundledLoop()),
      onLongPress: () => unawaited(_chooseBundledLoop()),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('bible-skip-previous'),
                    tooltip: _bundledSkipLabel(false),
                    icon: const Icon(Icons.skip_previous),
                    onPressed: _bundledSkipInProgress
                        ? null
                        : () => _skipBundledBible(false),
                  ),
                  Flexible(
                    child: ReaderNarrationButton(
                      controller: controller,
                      playLabel: 'Play Bible',
                      busy: _bundledSkipInProgress,
                      onLongPress: _openBibleAudioSettings,
                      audioOffHint:
                          'Audio is off. Open Bible Audio Settings in the gear menu.',
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('bible-skip-next'),
                    tooltip: _bundledSkipLabel(true),
                    icon: const Icon(Icons.skip_next),
                    onPressed: _bundledSkipInProgress
                        ? null
                        : () => _skipBundledBible(true),
                  ),
                ],
              ),
            ),
            if (speed != null && inlineSpeed) ...[
              speed,
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: loop),
              ),
            ] else
              loop,
          ],
        ),
        if (speed != null && !inlineSpeed) speed,
      ],
    );
  }

  void _toggleMacAutoscroll() {
    final controller = _macAutoScroll!;
    if (!controller.isSilentAutoscrollActive) {
      _tiltAutoScroll.stop(notify: false);
      controller.stopForManualInteraction();
    }
    controller.toggle(silent: true);
    _readerFocusNode.requestFocus();
  }

  Future<void> _openMacAutoscrollSettings() async {
    if (!Platform.isMacOS && _tiltAutoScroll.motionSource.isSupported) {
      await _openTiltSettings();
      return;
    }
    final controller = _macAutoScroll!;
    _readerShortcutsSuspended = true;
    final result = await showMacAutoscrollSettingsDialog(
      context: context,
      showAudioSettings: false,
      initial: MacAutoscrollPreferences(
        baseSpeed: controller.baseSpeed,
        lastNonzeroStep: controller.lastNonzeroStep,
        maximumStep: controller.maximumStep,
        statusBannerMode: controller.statusBannerMode,
        audioEnabled: controller.audioEnabled,
        speechRate: controller.speechRate,
        announceChapter: controller.announceChapter,
        announceVerseNumbers: controller.announceVerseNumbers,
      ),
    );
    if (!mounted) return;
    _readerShortcutsSuspended = false;
    if (result != null) {
      controller.updatePreferences(result);
      await AppSettingsService.instance.saveMacAutoscrollPreferences(result);
    }
    _readerFocusNode.requestFocus();
  }

  void _stopReaderAutoscroll() {
    _macAutoScroll?.stopForManualInteraction();
    _tiltAutoScroll.stop();
  }

  void _toggleTiltAutoScroll() {
    unawaited(
      toggleSilentReaderTilt(tilt: _tiltAutoScroll, speech: _macAutoScroll),
    );
  }

  Future<void> _loadTiltPreferences() async {
    final preferences = await _tiltPreferencesStore.load();
    if (!mounted) return;
    if (mounted) {
      _tiltAutoScroll.updatePreferences(preferences, showBanner: false);
    }
  }

  Future<void> _saveTiltPreferences(ReaderTiltPreferences preferences) async {
    _tiltAutoScroll.updatePreferences(preferences);
    await _tiltPreferencesStore.save(preferences);
  }

  Future<void> _openTiltSettings() async {
    _macAutoScroll?.stopForManualInteraction();
    await _tiltAutoScroll.stop();
    if (!mounted) return;
    await showReaderTiltSettingsSheet(
      context,
      preferences: _tiltAutoScroll.preferences,
      includeChapterTilt: false,
      onChanged: _saveTiltPreferences,
      onRecalibrate: () {
        Navigator.of(context).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tiltAutoScroll.activate();
        });
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      final androidBibleNarration =
          Platform.isAndroid && _bundledNarrator != null && _narrationRunning;
      if (androidBibleNarration) {
        _tiltAutoScroll.stop();
      } else if (!(_narrationMedia?.keepsSpeakingInBackground ?? false)) {
        _stopReaderAutoscroll();
      }
      unawaited(_locationPersistence.resumeAndFlush());
    }
  }

  @override
  void deactivate() {
    if (_macAutoScroll?.isActive ?? false) {
      _macAutoScroll?.stopWithoutNotification();
      _updateAutoscrollPersistenceSuspension();
    }
    _tiltAutoScroll.removeListener(_onTiltAutoScrollChanged);
    _tiltAutoScroll.stop(notify: false);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _tiltAutoScroll.addListener(_onTiltAutoScrollChanged);
  }

  bool _openingAdultLesson = false;

  Future<void> _openAdultLesson() async {
    if (_openingAdultLesson) return;
    _openingAdultLesson = true;
    try {
      _stopReaderAutoscroll();
      await JournalScreen.open(
        context,
        quarterly: true,
        lessonTextScale: _fontScale / _defaultFontScale,
      );
      if (mounted) _readerFocusNode.requestFocus();
    } finally {
      _openingAdultLesson = false;
    }
  }

  Future<void> _openBibleVersions(BibleReaderLocation location) async {
    _stopReaderAutoscroll();
    final openNote = StudyNoteEditorScope.editorOf(context);
    final target = await Navigator.of(context).push<BibleTranslationTarget>(
      MaterialPageRoute(
        builder: (_) => ValueListenableBuilder<double>(
          valueListenable: _referencePickerFontScale,
          builder: (context, fontScale, _) => BibleTranslationScreen(
            location: location,
            fontScale: fontScale,
            allowPromises: _readerShortcutsAvailable,
            allowPlayback: _macAutoScroll?.audioEnabled ?? false,
            onEditNote: openNote,
            bottomBarBuilder: _buildTranslationBottomBar,
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _highlightRefreshTick += 1);
    if (target == null) return;
    if (target.play) {
      await _playRangeFromVerse(target.blockId);
      return;
    }
    if (target.blockId != location.blockId || target.tool != null) {
      await _navigateToBlockId(target.blockId, recordHistory: true);
    }
    if (!mounted) return;
    switch (target.tool) {
      case null:
        break;
      case BibleTranslationTool.interlinear:
        // Word alignment belongs to KJV, never to substituted ASV words.
        setState(() => _interlinearEnabled = true);
        _readerFocusNode.requestFocus();
      case BibleTranslationTool.history:
        await _openHistory();
      case BibleTranslationTool.library:
        await _openLibrary();
      case BibleTranslationTool.promises:
        await _openPromises();
      case BibleTranslationTool.adultLesson:
        await _openAdultLesson();
      case BibleTranslationTool.commentary:
        await _openCommentary();
      case BibleTranslationTool.memory:
        await _openBibleMemory();
      case BibleTranslationTool.mode:
        await _openMode();
      case BibleTranslationTool.tiltScroll:
        _toggleTiltAutoScroll();
      case BibleTranslationTool.tiltSettings:
        await _openTiltSettings();
      case BibleTranslationTool.autoScroll:
        _toggleMacAutoscroll();
      case BibleTranslationTool.autoScrollSettings:
        await _openMacAutoscrollSettings();
    }
  }

  Widget _buildTranslationBottomBar(
    BuildContext context,
    int bookNumber,
    ValueChanged<BibleTranslationTool> openTool,
  ) => ViewerBottomBar(
    themeMode: widget.themeMode,
    onToggleThemeMode: _toggleThemeMode,
    bookNumber: bookNumber,
    interlinearEnabled: false,
    interlinearLabel: 'Open KJV Interlinear at this verse',
    onToggleInterlinear: () => openTool(BibleTranslationTool.interlinear),
    onHistory: () => openTool(BibleTranslationTool.history),
    onLibrary: () => openTool(BibleTranslationTool.library),
    onPromises: _readerShortcutsAvailable
        ? () => openTool(BibleTranslationTool.promises)
        : null,
    onAdultLesson: _readerShortcutsAvailable
        ? () => openTool(BibleTranslationTool.adultLesson)
        : null,
    usePhoneShortcutLayout: _usePhoneReaderToolbar,
    onDecreaseFont: _decreaseFont,
    onIncreaseFont: _increaseFont,
    tiltAutoScrollController: _tiltAutoScroll,
    onToggleTiltAutoScroll: () => openTool(BibleTranslationTool.tiltScroll),
    onOpenTiltAutoScrollSettings: () =>
        openTool(BibleTranslationTool.tiltSettings),
    macAutoScrollController: _macAutoScroll,
    onToggleMacAutoScroll: () => openTool(BibleTranslationTool.autoScroll),
    onOpenMacAutoScrollSettings: () =>
        openTool(BibleTranslationTool.autoScrollSettings),
    onCommentary: () => openTool(BibleTranslationTool.commentary),
    onMemory: () => openTool(BibleTranslationTool.memory),
    onMode: () => openTool(BibleTranslationTool.mode),
    canDecreaseFont: _fontScale > _minFontScale,
    canIncreaseFont: _fontScale < _maxFontScale,
    backgroundColor:
        Theme.of(context).bottomAppBarTheme.color ??
        Theme.of(context).colorScheme.surface,
  );

  Future<void> _openCommentary() async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CommentaryResearchScreen(
          bookId: _bookNumber,
          chapter: _chapter,
          verse: _verse,
          bookName: _bookNames[_bookNumber] ?? 'Book $_bookNumber',
          fontScale: _fontScale,
        ),
      ),
    );
  }

  Future<void> _saveLastTagTabIndex(int index) async {
    final normalized = index.clamp(0, 1).toInt();
    if (_lastTagTabIndex == normalized) return;
    setState(() {
      _lastTagTabIndex = normalized;
    });
    await AppSettingsService.instance.saveLastTagTabIndex(normalized);
  }

  void _resetRapidTagArmed() {
    if (!_rapidTagState.isArmed) return;
    setState(() {
      _rapidTagState.reset();
    });
  }

  Future<PassageData> _currentPassageOrLoad() async {
    return _buildCurrentPassage();
  }

  PassageData _buildCurrentPassage() {
    final lines = _viewerData.loadedLines;
    return PassageData(
      bookNumber: _bookNumber,
      bookName: _bookNames[_bookNumber] ?? 'Book $_bookNumber',
      chapter: _chapter,
      lines: lines,
    );
  }

  void _handleSelectedVisibilityChanged(bool isVisible) {
    if (_selectedIsVisible == isVisible || !mounted) return;
    setState(() {
      _selectedIsVisible = isVisible;
    });
  }

  List<HashTagTarget> _currentTagTargets(PassageData passage) {
    final selection = HashTagRepository().buildSelectionTargets(
      passage: passage,
      selection: _rangeSelection,
      currentBookNumber: _bookNumber,
      currentChapter: _chapter,
      currentVerse: _verse,
    );
    return selection;
  }

  Future<void> _showTagScreen({
    required NavigatorState navigator,
    required PassageData passage,
    required List<HashTagTarget> targets,
    required HashTagLaunchMode launchMode,
    String tagSymbol = '#',
    String? initialTag,
  }) {
    final launcher = tagSymbol == r'$'
        ? showDollarTagScreen
        : showHashTagScreen;
    return launcher(
      navigator,
      passage: passage,
      selection: _rangeSelection,
      selectionTargets: targets,
      fontScale: _fontScale,
      initialTabIndex: _lastTagTabIndex,
      launchMode: launchMode,
      onTagTabChanged: _saveLastTagTabIndex,
      initialTag: initialTag,
      onSelectBlockId: _openBlockId,
    );
  }

  Future<void> _applyRapidTagTargets({
    required NavigatorState navigator,
    required PassageData passage,
    required List<HashTagTarget> targets,
    required HashTagRepository repository,
    required String defaultTag,
  }) async {
    setState(() {
      _isRapidTagApplying = true;
    });
    try {
      final defaultCategory = await repository.loadDefaultTagCategory();
      final result = await repository.quickApplyTargets(
        targets: targets,
        tag: defaultTag,
        category: defaultCategory,
      );
      if (!mounted) return;
      if (result.tag == null) {
        await _showTagScreen(
          navigator: navigator,
          passage: passage,
          targets: targets,
          launchMode: HashTagLaunchMode.scriptureOnly,
          initialTag: defaultTag,
        );
        _bumpMarkupRefresh();
        return;
      }
      _showReaderFeedback(
        context,
        result.inserted == 0 && result.skipped > 0
            ? 'Already in ${result.tag}'
            : 'Tagged ${result.tag}',
        fontScale: _fontScale,
        isRapid: true,
      );
      _bumpMarkupRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _isRapidTagApplying = false;
        });
      } else {
        _isRapidTagApplying = false;
      }
    }
  }

  Future<void> _openTagButton() async {
    try {
      final navigator = Navigator.of(context);
      final passage = await _currentPassageOrLoad();
      if (!mounted) return;
      final targets = _currentTagTargets(passage);
      final repository = HashTagRepository();
      final defaultTag = await repository.loadDefaultTag();
      if (!mounted) return;
      await _showTagScreen(
        navigator: navigator,
        passage: passage,
        targets: targets,
        launchMode: HashTagLaunchMode.scriptureOnly,
        initialTag: defaultTag,
      );
      _bumpMarkupRefresh();
    } catch (error) {
      if (!mounted) return;
      _showReaderFeedback(
        context,
        'Could not open # tags: $error',
        fontScale: _fontScale,
      );
    }
  }

  Future<void> _openDollarTagButton() async {
    try {
      final repository = HashTagRepository();
      final defaultTag = await repository.loadDefaultTag();
      if (!mounted) return;
      final selectedTag = defaultTag?.trim() ?? '';
      if (selectedTag.isEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Presentation Setup'),
              content: const Text(
                'Create or select a #tag study chain before preparing a presentation.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('OK'),
                ),
              ],
            );
          },
        );
        return;
      }
      await openTagPresentationPrep(
        context,
        request: TagPresentationPrepRequest(tagName: selectedTag),
      );
    } catch (error) {
      if (!mounted) return;
      _showReaderFeedback(
        context,
        'Could not open presentation setup: $error',
        fontScale: _fontScale,
      );
    }
  }

  Future<void> _openRapidTagButton() async {
    if (_isRapidTagApplying) return;
    try {
      final navigator = Navigator.of(context);
      final passage = await _currentPassageOrLoad();
      if (!mounted) return;
      final targets = _currentTagTargets(passage);
      final repository = HashTagRepository();
      final defaultTag = await repository.loadDefaultTag();
      if (!mounted) return;

      if (defaultTag == null) {
        await _showTagScreen(
          navigator: navigator,
          passage: passage,
          targets: targets,
          launchMode: HashTagLaunchMode.scriptureOnly,
          initialTag: null,
        );
        _bumpMarkupRefresh();
        return;
      }

      await _applyRapidTagTargets(
        navigator: navigator,
        passage: passage,
        targets: targets,
        repository: repository,
        defaultTag: defaultTag,
      );
    } catch (error) {
      if (!mounted) return;
      _showReaderFeedback(
        context,
        'Could not open rapid # tags: $error',
        fontScale: _fontScale,
      );
    }
  }
}

/// Flip to true locally to bring back the debug diagnostic panel below for
/// another autoscroll-smoothness measurement pass; keep false otherwise so
/// it doesn't cover the reader and block verse selection during normal use.
const bool _showAutoScrollDiagnosticPanel = false;

/// Debug-only overlay for the Android autoscroll smoothness investigation.
/// Runs a fixed-duration, fixed-speed autoscroll with no sensor input and
/// exports a bounded per-frame CSV via [readerAutoScrollDiagnostics]. Never
/// built outside `kDebugMode`; not reachable from any production entry point.
class _AutoScrollDiagnosticPanel extends StatefulWidget {
  const _AutoScrollDiagnosticPanel({required this.controller});

  final ReaderTiltAutoScrollController controller;

  @override
  State<_AutoScrollDiagnosticPanel> createState() =>
      _AutoScrollDiagnosticPanelState();
}

class _AutoScrollDiagnosticPanelState
    extends State<_AutoScrollDiagnosticPanel> {
  static const _testSpeeds = <double>[10, 20, 40, 80, 160, 320];
  static const _captureDuration = Duration(seconds: 45);
  bool _running = false;
  String? _lastExportName;

  void _onFrameTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      final build = timing.buildDuration.inMicroseconds;
      final raster = timing.rasterDuration.inMicroseconds;
      final total = timing.totalSpan.inMicroseconds;
      readerAutoScrollDiagnostics.recordEvent(
        'frame_timing build=${build}us raster=${raster}us total=${total}us',
      );
    }
  }

  Future<void> _runTest(double speed) async {
    debugPrint('AUTOSCROLL_DEBUG_TAP speed=$speed running=$_running');
    if (_running) return;
    setState(() => _running = true);
    readerAutoScrollDiagnostics.start();
    SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
    await widget.controller.debugRunConstantSpeedDiagnostic(speed);
    await Future.delayed(_captureDuration);
    widget.controller.debugStopConstantSpeedDiagnostic();
    SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
    final file = await readerAutoScrollDiagnostics.stopAndExport(
      label: 'autoscroll_diag_speed${speed.toStringAsFixed(0)}',
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      _lastExportName = file?.path.split('/').last;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: SafeArea(
        bottom: false,
        child: Material(
          color: const Color(0xFFFF00FF),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final speed in _testSpeeds)
                      SizedBox(
                        height: 48,
                        width: 64,
                        child: ElevatedButton(
                          onPressed: _running ? null : () => _runTest(speed),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.black,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(
                            'D${speed.toStringAsFixed(0)}',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      ),
                  ],
                ),
                Text(
                  _running ? 'capturing…' : (_lastExportName ?? 'idle'),
                  style: const TextStyle(color: Colors.black, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
