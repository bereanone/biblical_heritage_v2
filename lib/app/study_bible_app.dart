import 'dart:async';
import 'dart:convert';
import '../features/reader/presentation/bible_explorer_screen.dart';
import '../features/sabbath_school/data/adult_lesson_repository.dart';
import '../features/library/presentation/watch_library_catalog.dart';
import '../features/library/presentation/watch_library_reader_coordinator.dart';
import '../features/library/presentation/library_book_reader_screen.dart';
import '../features/library/data/library_catalog_service.dart';
import '../features/purchases/data/android_purchase_service.dart';
import '../features/purchases/presentation/android_access_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../features/journal/data/journal_repository.dart';
import '../features/journal/presentation/journal_screen.dart';
import '../features/journal/presentation/journal_incoming_file.dart';
import '../core/app_info/store_update_notice.dart';
import '../features/purchases/data/apple_purchase_service.dart';
import '../features/purchases/presentation/apple_access_gate.dart';
import 'package:flutter/foundation.dart';
import '../features/partners/data/ministry_enrollment_service.dart';
import '../features/partners/presentation/ministry_enrollment_gate.dart';
import '../core/audio/synthesis_thermal_gate.dart';
import '../features/reader/presentation/memory_schedule/memory_schedule_reminder.dart';

import '../core/navigation/app_route_observer.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/app_settings_service.dart';
import '../core/theme/app_theme_mode.dart';
import '../core/theme/theme_preferences.dart';
import '../features/entry/presentation/entry_screen.dart';

class StudyBibleApp extends StatefulWidget {
  const StudyBibleApp({super.key});

  @override
  State<StudyBibleApp> createState() => _StudyBibleAppState();
}

class _StudyBibleAppState extends State<StudyBibleApp> {
  final _audioMessages = GlobalKey<ScaffoldMessengerState>();
  bool _temperatureNoticeVisible = false;
  final _navigator = GlobalKey<NavigatorState>();
  late final MacMemoryReminderService _memoryReminders;
  late final WatchLibraryReaderCoordinator _watchLibraryReader;
  AppThemeMode _themeMode = AppThemeMode.sepia;
  AppVisualSettings? _visualSettings;
  bool _loadedTheme = false;
  AppLifecycleListener? _lessonUpdates;
  StreamSubscription<void>? _journalWordImports;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      final lessons = AdultLessonRepository.instance;
      unawaited(lessons.syncIfEnabled());
      _lessonUpdates = AppLifecycleListener(
        onResume: () => unawaited(lessons.syncIfEnabled()),
      );
    }
    WatchLibraryCatalog.initialize();
    _watchLibraryReader = WatchLibraryReaderCoordinator(
      playback: WatchLibraryCatalog.playback,
      openBook: _openWatchLibraryBook,
      openBible: _openWatchBible,
    );
    SynthesisThermalGate.instance.waitingForTemperature.addListener(
      _temperatureChanged,
    );
    _memoryReminders = MacMemoryReminderService(_navigator)..start();
    ThemePreferences.themeModeListenable.addListener(_handleThemeModeChanged);
    _loadThemeMode();
  }

  @override
  void dispose() {
    unawaited(_journalWordImports?.cancel());
    _lessonUpdates?.dispose();
    if (_lessonUpdates != null) AdultLessonRepository.instance.stopUpdates();
    _watchLibraryReader.dispose();
    SynthesisThermalGate.instance.waitingForTemperature.removeListener(
      _temperatureChanged,
    );
    _memoryReminders.dispose();
    ThemePreferences.themeModeListenable.removeListener(
      _handleThemeModeChanged,
    );
    super.dispose();
  }

  Future<void> _openWatchBible() async {
    final navigator = _navigator.currentState;
    if (!mounted ||
        navigator == null ||
        WatchLibraryCatalog.playback.value?.mode != 'bible') {
      return;
    }
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => BibleExplorerScreen(
            themeMode: _themeMode,
            onThemeChanged: _setThemeMode,
          ),
        ),
      ),
    );
  }

  Future<void> _openWatchLibraryBook(String bookId) async {
    final item = await LibraryCatalogService.instance.loadItemById(bookId);
    if (!mounted ||
        item == null ||
        WatchLibraryCatalog.playback.value?.mode != 'library' ||
        WatchLibraryCatalog.playback.value?.bookId != bookId) {
      return;
    }
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LibraryBookReaderScreen(
            item: item,
            themeMode: _themeMode,
            onThemeChanged: _setThemeMode,
            onReturnToBible: () async {
              await WatchLibraryCatalog.visibleReader('bible');
              if (!await WatchLibraryReaderNavigation.openBible()) {
                navigator.pop();
                await _openWatchBible();
              }
            },
          ),
        ),
      ),
    );
  }

  void _temperatureChanged() {
    final waiting = SynthesisThermalGate.instance.waitingForTemperature.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messages = _audioMessages.currentState;
      if (waiting && !_temperatureNoticeVisible) {
        _temperatureNoticeVisible = true;
        messages?.showSnackBar(
          const SnackBar(
            duration: Duration(days: 1),
            content: Text(
              'Paused to let your phone cool down. Audio generation will resume when it’s safe.',
            ),
          ),
        );
      } else if (!waiting && _temperatureNoticeVisible) {
        _temperatureNoticeVisible = false;
        messages?.hideCurrentSnackBar();
        if (!SynthesisThermalGate.instance.paused) {
          messages?.showSnackBar(
            const SnackBar(
              content: Text('The phone has cooled. Audio creation can resume.'),
            ),
          );
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _handleThemeModeChanged() {
    final mode = ThemePreferences.themeModeListenable.value;
    if (!mounted) return;
    setState(() {
      _themeMode = mode;
      _visualSettings = AppSettingsService.instance.presetForMode(mode);
    });
  }

  Future<void> _loadThemeMode() async {
    final mode = await ThemePreferences.instance.loadThemeMode();
    await AppSettingsService.instance.applyThemePreset(mode);
    final settings = await AppSettingsService.instance.loadVisualSettings(mode);
    if (!mounted) return;
    setState(() {
      _themeMode = mode;
      _visualSettings = settings;
      _loadedTheme = true;
    });
    // Keep the latest native destination while preferences load. Navigate only
    // after the entry route and root Navigator exist, including a cold wake.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _watchLibraryReader.start();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        _journalWordImports =
            const EventChannel('studybible/journal_word_import')
                .receiveBroadcastStream()
                .asyncMap(_openJournalWordFile)
                .listen(null, onError: _showJournalWordImportError);
      }
    });
  }

  Future<void> _openJournalWordFile(Object? event) async {
    if (!mounted || event is! Map) return;
    final error = event['error'];
    if (error is String) {
      _showJournalWordImportError(error);
      return;
    }
    try {
      final imported = await readIncomingJournalFile(
        _navigator.currentContext,
        event,
      );
      if (!mounted || imported == null) return;
      final source = imported.document;
      final note = await JournalRepository.instance.create(
        title: source.title,
        html: source.html,
        position: source.position,
        links: source.links,
        annotations: source.annotations,
        wordOriginal: !imported.converted && event['original'] is Map
            ? jsonEncode(event['original'])
            : null,
        originalSnapshot: imported.converted ? null : source.encode(),
        pageSetup: source.pageSetup,
      );
      final navigator = _navigator.currentState;
      if (mounted && navigator != null) {
        unawaited(JournalScreen.openStudyNote(navigator.context, note.id));
      }
    } catch (error) {
      _showJournalWordImportError(
        error is FormatException
            ? error.message
            : 'Could not import the Word document into Journal.',
      );
    }
  }

  void _showJournalWordImportError(Object error) {
    _audioMessages.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          error is String ? error : 'Could not open the Word document.',
        ),
      ),
    );
  }

  Future<void> _setThemeMode(AppThemeMode mode) async {
    final settings = AppSettingsService.instance.presetForMode(mode);
    setState(() {
      _themeMode = mode;
      _visualSettings = settings;
    });
    await ThemePreferences.instance.saveThemeMode(mode);
  }

  Widget _entry() {
    final entry = EntryScreen(
      themeMode: _themeMode,
      onThemeChanged: _setThemeMode,
    );
    if (defaultTargetPlatform != TargetPlatform.android) return entry;
    return MinistryEnrollmentGate(
      service: MinistryEnrollmentService.instance,
      child: entry,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Biblical Heritage StudyBible 2.0',
      scaffoldMessengerKey: _audioMessages,
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(_themeMode, settings: _visualSettings),
      navigatorObservers: [appRouteObserver],
      builder: (context, child) {
        final apple =
            !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.macOS);
        final content = child ?? const SizedBox.shrink();
        if (applePurchasesEnabled && apple) {
          return AppleAccessGate(child: content);
        }
        if (androidPurchasesEnabled &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android) {
          return MinistryEnrollmentGate(
            service: MinistryEnrollmentService.instance,
            child: AndroidAccessGate(child: content),
          );
        }
        return content;
      },
      home: _loadedTheme
          ? StoreUpdateNotice(child: _entry())
          : const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
