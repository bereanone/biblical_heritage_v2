import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'study_location_notes.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html_parser;
import 'journal_webview.dart';

import '../../../core/bootstrap/library_root_service.dart';
import '../../../core/theme/app_theme_mode.dart';
import '../../../core/theme/reader_toolbar_badge.dart';
import '../../../core/theme/theme_preferences.dart';
import '../../dictionary/presentation/dictionary_lookup.dart';
import '../../library/presentation/library_screen.dart';
import '../../library/presentation/library_verse_popup.dart';
import '../../pdf/pdf_journal_import.dart';
import '../../pdf/pdf_review.dart';
import '../../pdf/pdf_reading_state.dart';
import '../../pdf/pdf_source_document_store.dart';
import '../../../core/widgets/document_view_switch.dart';
import '../../promises/presentation/promises_button.dart';
import '../../promises/presentation/promises_dialog.dart';
import '../../reader/presentation/bible_explorer_screen.dart';
import '../../reader/presentation/tag_detail_screen_launcher.dart';
import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../../sabbath_school/data/adult_lesson_repository.dart';
import '../../utilities/presentation/library_root_setup_screen.dart';
import '../data/journal_document_file.dart';
import '../data/journal_document_snapshot.dart';
import '../data/journal_file_import.dart';
import '../data/journal_preserved_html.dart';
import '../data/journal_document_export.dart';
import '../data/journal_export.dart';
import '../data/journal_file_locations.dart';
import '../data/journal_page_setup.dart';
import '../data/journal_repository.dart';
import '../data/journal_word_file.dart';
import 'journal_documents_dialog.dart';
import 'journal_editor.dart';
import 'journal_read_source.dart';
import 'journal_lesson_source.dart';
import 'journal_lesson_navigation.dart';
import 'journal_source_controls.dart';
import 'journal_locations_dialog.dart';
import 'journal_page_setup_dialog.dart';
import 'journal_print.dart';
import 'journal_workspace_layout.dart';
import 'journal_file_menu.dart';
import '../data/journal_tag_list.dart';
import 'journal_tag_list_send.dart';
import 'journal_tag_send.dart';
import 'journal_version_history.dart';
import 'journal_save_button.dart';
import 'journal_save_queue.dart';
import 'journal_word_import_dialog.dart';

const _journalFiles = MethodChannel('studybible/journal_files');

enum _CloseFileChoice { save, discard }

bool get _supportsOriginalFiles => Platform.isIOS || Platform.isMacOS;

Future<Map<String, Object?>> _journalPickerLocation({
  bool opening = false,
  String? originalPath,
}) async {
  if (!Platform.isMacOS) return {};
  if (originalPath != null && originalPath.startsWith('/')) {
    return {'directory': File(originalPath).parent.path};
  }
  return {
    'directory': await JournalFileLocations.pickerDirectory(opening: opening),
  };
}

class JournalScreen extends StatefulWidget {
  const JournalScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    this.initialDocumentId,
    this.initialContext,
    this.lessonOnly = false,
    this.lessonTextScale = 1,
  });
  final AppThemeMode themeMode;
  final ValueChanged<AppThemeMode> onThemeChanged;
  final String? initialDocumentId;
  final JournalContext? initialContext;
  final bool lessonOnly;
  final double lessonTextScale;

  static final _openRoutes = Expando<Route<void>>();
  static final _openLessonRoutes = Expando<Route<void>>();

  static Future<void> openStudyNote(BuildContext context, String id) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => ValueListenableBuilder<AppThemeMode>(
            valueListenable: ThemePreferences.themeModeListenable,
            builder: (_, mode, _) => JournalScreen(
              themeMode: mode,
              onThemeChanged: ThemePreferences.instance.saveThemeMode,
              initialDocumentId: id,
            ),
          ),
        ),
      );

  static Future<void> open(
    BuildContext context, {
    bool quarterly = false,
    double lessonTextScale = 1,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final openRoutes = quarterly ? _openLessonRoutes : _openRoutes;
    final existing = openRoutes[navigator];
    if (existing != null && existing.isActive) {
      navigator.popUntil((route) => identical(route, existing));
      return;
    }
    final route = MaterialPageRoute<void>(
      builder: (_) => ValueListenableBuilder<AppThemeMode>(
        valueListenable: ThemePreferences.themeModeListenable,
        builder: (_, mode, _) => JournalScreen(
          themeMode: mode,
          onThemeChanged: ThemePreferences.instance.saveThemeMode,
          lessonOnly: quarterly,
          lessonTextScale: lessonTextScale,
        ),
      ),
    );
    openRoutes[navigator] = route;
    try {
      await navigator.push(route);
    } finally {
      if (identical(openRoutes[navigator], route)) {
        openRoutes[navigator] = null;
      }
    }
  }

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen>
    with WidgetsBindingObserver {
  final repo = JournalRepository.instance;
  final title = TextEditingController();
  final titleFocus = FocusNode();
  bool editorOwnsInput = false;
  bool journalFocus = false;
  final sourceNavigators = List.generate(2, (_) => GlobalKey<NavigatorState>());
  final openedSources = <int>{};
  JournalDocument? document;
  List<JournalContext> links = [];
  WebViewController? editor;
  final saves = JournalSaveQueue();
  String status = 'Opening Journal…';
  String? failure;
  int?
  conflictDraftId; // Set while this editor's draft conflicts with a newer save.
  int source = 0, editorGeneration = 0;
  JournalPaneMode paneMode = JournalPaneMode.split;
  bool phoneSources = false, loading = true, switching = false;
  bool closing = false;
  bool exporting = false;
  bool pageSetupOpen = false;
  bool openingPdf = false;
  bool _editWhenReady = false;
  double fraction = .55;
  PromiseReturnPosition? promisePosition;
  DateTime lessonDay = lessonDate(DateTime.now());
  late double _lessonTextScale = widget.lessonTextScale;
  String? citation;
  String currentHtml = '<p><br></p>', currentPosition = '{}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    titleFocus.addListener(() {
      if (!mounted) return;
      setState(() {
        if (titleFocus.hasFocus) editorOwnsInput = false;
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    titleFocus.dispose();
    title.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      unawaited(_flush(readEditor: false));
    }
  }

  void _error(Object error) {
    if (mounted) {
      setState(() {
        failure = '$error';
        status = 'Not saved — retry';
      });
    }
  }

  Future<void> _load() async {
    try {
      final layout = await repo.layout();
      source = (layout['source'] as int? ?? 0).clamp(0, 3);
      paneMode =
          JournalPaneMode.values
              .where((mode) => mode.name == layout['paneMode'])
              .firstOrNull ??
          (layout['showSources'] == false
              ? JournalPaneMode.journalOnly
              : JournalPaneMode.split);
      phoneSources = paneMode == JournalPaneMode.sourcesOnly;
      if (widget.initialDocumentId != null) {
        if (paneMode == JournalPaneMode.sourcesOnly) {
          paneMode = JournalPaneMode.split;
        }
        phoneSources = false;
      }
      fraction = (layout['fraction'] as num? ?? .55).toDouble().clamp(.35, .7);
      final docs = await repo.list();
      final wanted = widget.initialDocumentId ?? layout['document'] as String?;
      final matches = docs.where((d) => d.id == wanted);
      final stayClosed =
          !widget.lessonOnly &&
          widget.initialDocumentId == null &&
          widget.initialContext == null &&
          layout.containsKey('document') &&
          wanted == null;
      final selected = stayClosed
          ? null
          : matches.isNotEmpty
          ? matches.first
          : docs.isNotEmpty
          ? docs.first
          : widget.lessonOnly
          ? null
          : await repo.create();
      if (selected != null && widget.initialContext != null) {
        await repo.link(selected.id, widget.initialContext!);
      }
      if (!mounted) return;
      if (selected != null) {
        _setDocument(selected);
        links = await repo.contexts(selected.id);
      }
      if (mounted) {
        setState(() {
          loading = false;
          status = 'Saved on this device';
        });
        if (widget.lessonOnly) unawaited(_openQuarterly());
      }
    } catch (error) {
      _error(error);
    }
  }

  void _setDocument(JournalDocument value) {
    document = value;
    journalFocus = false;
    title.text = value.title;
    editorOwnsInput = false;
    currentHtml = value.html;
    currentPosition = value.position;
    editor = null;
    editorGeneration++;
    failure = null;
    conflictDraftId = null;
    saves.reset();
  }

  Future<void> _layout({
    bool closingDocument = false,
    bool finishingClose = false,
  }) async {
    if (closing && !finishingClose) return;
    try {
      await repo.saveLayout({
        if (!widget.lessonOnly) ...{
          'source': source,
          'showSources': paneMode != JournalPaneMode.journalOnly,
          'paneMode': paneMode.name,
          'fraction': fraction,
          'document': closingDocument ? null : document?.id,
        },
        'lessonDay': lessonDay.toIso8601String(),
      });
    } catch (error) {
      _error(error);
    }
  }

  void _changed(String html, String position) {
    if (switching || closing || document == null) return;
    currentHtml = html;
    currentPosition = position;
    _queueSave();
  }

  void _queueSave({
    JournalPageSetup? pageSetup,
    JournalPageSetup Function(JournalPageSetup)? updatePageSetup,
  }) {
    final id = document?.id;
    if (!mounted ||
        id == null ||
        (failure != null && conflictDraftId == null)) {
      return;
    }
    if (pageSetup != null || updatePageSetup != null) {
      saves.changeSetup(
        document!.pageSetup,
        to: pageSetup,
        update: updatePageSetup,
      );
    }
    if (conflictDraftId == null) setState(() => status = 'Saving…');
    // Coalesced: one waiting save reads the newest text when it starts.
    saves.request((setup) => _save(id, setup));
  }

  Future<JournalSaveOutcome> _save(String id, JournalPageSetup? setup) async {
    if (document?.id != id) return JournalSaveOutcome.saved; // Switched notes.
    if (failure != null && conflictDraftId == null) {
      return JournalSaveOutcome.failed;
    }
    try {
      // While conflicted, the stale revision makes this update the one draft.
      document = await repo.save(
        document!,
        title: title.text,
        html: currentHtml,
        position: currentPosition,
        pageSetup: setup,
        conflictDraftId: conflictDraftId,
      );
      if (mounted) setState(() => status = 'Saved on this device');
      return JournalSaveOutcome.saved;
    } on JournalConflict catch (conflict) {
      conflictDraftId = conflict.draftId;
      _error(conflict);
      if (mounted) setState(() => status = 'Draft kept — not saved to note');
      return JournalSaveOutcome.draftKept;
    } catch (error) {
      _error(error);
      if (mounted && conflictDraftId != null) {
        setState(() => status = 'Latest draft not saved — keep this note open');
      }
      return JournalSaveOutcome.failed;
    }
  }

  Future<bool> _flush({
    bool closingDocument = false,
    bool readEditor = true,
  }) async {
    if (closing && !closingDocument) return false;
    try {
      if (widget.lessonOnly) {
        await _layout();
        return failure == null;
      }
      final controller = editor;
      final noteId = document?.id;
      var restartEditor = false;
      if (readEditor && controller != null && !switching) {
        try {
          final snapshot = await readJournalEditorSnapshot(controller);
          if (!mounted || document?.id != noteId) return false;
          if (editor == controller) {
            currentHtml = snapshot.html;
            currentPosition = snapshot.position;
          }
        } on JournalEditorUnavailable catch (error) {
          if (!mounted || document?.id != noteId) return false;
          debugPrint('Journal snapshot unavailable: $error');
          restartEditor = editor == controller;
        }
      }
      _queueSave();
      await saves.idle;
      if (failure == null && !closingDocument) await _layout();
      if (mounted &&
          restartEditor &&
          document?.id == noteId &&
          editor == controller &&
          !closing &&
          failure == null) {
        // The database is synchronized before a replacement editor reads it.
        setState(() {
          editor = null;
          editorGeneration++;
        });
        _journalMessage(
          'Writing tools are reloading with the latest text Journal received.',
        );
      }
    } catch (error) {
      _error(error);
    }
    return failure == null;
  }

  Future<void> _closeDocument({bool leaveJournal = false}) async {
    if (closing || switching || exporting) return;
    if (widget.lessonOnly) {
      if (leaveJournal && await _flush() && mounted) {
        Navigator.of(context).pop();
      }
      return;
    }
    if (document == null) return;
    FocusScope.of(context).unfocus();
    setState(() => closing = true);
    try {
      if (!await _flush(closingDocument: true) || !mounted) return;
      final note = document!;
      if (!await _confirmCloseFile(note) || !mounted) return;
      await _layout(closingDocument: !leaveJournal, finishingClose: true);
      if (!mounted || failure != null) return;
      if (leaveJournal) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        document = null;
        title.clear();
        links = [];
        editor = null;
        currentHtml = '<p><br></p>';
        currentPosition = '{}';
      });
    } on PlatformException catch (error) {
      _journalMessage(error.message ?? 'Could not save the document.');
    } catch (error) {
      _journalMessage('Could not close the document: $error');
    } finally {
      if (mounted) setState(() => closing = false);
    }
  }

  Future<bool> _confirmCloseFile(JournalDocument note) async {
    if (!_supportsOriginalFiles) return true;
    final saved = await repo.savedFile(note.id);
    if (saved == null) return true;
    final draft = await _documentSnapshot(note);
    if (!mounted || document?.id != note.id) return false;
    if (draft.encode() == saved.snapshot) return true;

    final original = (jsonDecode(saved.reference) as Map)
        .cast<String, Object?>();
    final name = original['name'] as String;
    final baseline = saved.snapshot;
    final previous = baseline == null
        ? null
        : JournalDocumentFile.decodeSavedSnapshot(baseline);
    final choice = await showDialog<_CloseFileChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Save changes to “$name”?'),
        content: Text(
          baseline == null
              ? 'Journal will keep a local draft if you close without saving to the file.'
              : 'If you choose Don’t Save, Journal will reopen the last saved version.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _CloseFileChoice.discard),
            child: Text(
              baseline == null ? 'Close Without Saving' : 'Don’t Save',
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _CloseFileChoice.save),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || document?.id != note.id || choice == null) return false;
    if (choice == _CloseFileChoice.save) {
      final target = original['needsSelection'] == true
          ? await _connectSavedFile(note, original)
          : original;
      if (target == null || !mounted) return false;
      return _saveToOriginal(note, target, confirmReplacement: false);
    }
    if (previous != null) {
      await repo.checkpoint(note, snapshot: draft.encode());
      final restored = await repo.save(
        note,
        title: previous.title,
        html: previous.html,
        position: '{}',
        restoreLinks: previous.links,
        restoreAnnotations: previous.annotations,
        pageSetup: previous.pageSetup,
      );
      if (!mounted || document?.id != note.id) return false;
      setState(() {
        _setDocument(restored);
        links = previous.links;
      });
    }
    return true;
  }

  Future<void> _openDocument(JournalDocument next) async {
    if (!await _flush() || !mounted) return;
    switching = true;
    if (document case final current? when !widget.lessonOnly) {
      await repo.checkpoint(current);
    }
    final fresh = await repo.get(next.id);
    final contexts = await repo.contexts(next.id);
    if (!mounted) return;
    setState(() {
      _setDocument(fresh);
      links = contexts;
      switching = false;
      phoneSources = false;
      if (paneMode == JournalPaneMode.sourcesOnly) {
        paneMode = JournalPaneMode.split;
      }
    });
    await _layout();
  }

  Future<void> _documents({required JournalContext contextFilter}) async {
    if (!await _flush() || !mounted) return;
    final docs = await repo.list(contextKey: contextFilter.key);
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(contextFilter.label),
        content: SizedBox(
          width: 480,
          height: 340,
          child: docs.isEmpty
              ? const Center(child: Text('No notes linked here yet.'))
              : ListView(
                  children: [
                    for (final d in docs)
                      ListTile(
                        title: Text(
                          d.title.isEmpty ? 'Untitled note' : d.title,
                        ),
                        subtitle: Text(
                          html_parser.parseFragment(d.html).text ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: d.id == document?.id,
                        onTap: () => Navigator.pop(ctx, d.id),
                      ),
                  ],
                ),
        ),
        actions: [
          if (document != null &&
              !links.any((link) => link.key == contextFilter.key))
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'link-current'),
              child: const Text('Link current note'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'new'),
            child: const Text('New linked note'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'link-current' && document != null) {
      await _link(contextFilter);
    } else if (choice == 'new') {
      await _openDocument(
        await repo.create(context: contextFilter, folderId: document?.folderId),
      );
    } else if (choice != null) {
      await _openDocument(await repo.get(choice));
    }
  }

  Future<String?> _moveNoteToTrash(JournalDocument note) async {
    if (document?.id != note.id) {
      await repo.moveToTrash(note.id);
      return document?.id;
    }
    if (!await _flush() || !mounted) {
      throw StateError('Save the open note before moving it to Trash.');
    }
    setState(() => switching = true);
    try {
      final next = await repo.trashOpenNote(note);
      final nextLinks = await repo.contexts(next.id);
      if (!mounted) return null;
      setState(() {
        _setDocument(next);
        links = nextLinks;
      });
      await _layout();
      return next.id;
    } finally {
      if (mounted) setState(() => switching = false);
    }
  }

  Future<void> _openELibraryLocation() async {
    final service = LibraryRootService.instance;
    final previous = await service.loadSelection();
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const LibraryRootSetupScreen()),
    );
    final current = await service.loadSelection();
    if (mounted && previous.path != current.path) {
      setState(() => sourceNavigators[1] = GlobalKey<NavigatorState>());
    }
  }

  Future<void> _browseDocuments({bool moving = false}) async {
    if (openingPdf) return;
    if (moving && (document == null || !await _flush())) return;
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    if (Platform.isIOS) {
      // WKWebView owns its keyboard independently of Flutter's focus scope.
      try {
        await editor?.runJavaScript('document.activeElement?.blur()');
      } on PlatformException {
        // The picker also fits above the keyboard if the WebView is unavailable.
      }
      if (!mounted) return;
    }
    final active = document;
    final recentPdfs = !moving && Platform.isMacOS ? loadRecentPdfs() : null;
    final choice = await showDialog<JournalDocumentChoice>(
      context: context,
      builder: (_) => JournalDocumentsDialog(
        repository: repo,
        current: active,
        moving: moving,
        recentPdfs: recentPdfs,
        onTrash: _moveNoteToTrash,
        onLocations: () => showDialog<void>(
          context: context,
          builder: (_) =>
              JournalLocationsDialog(onELibraryLocation: _openELibraryLocation),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    try {
      switch (choice.action) {
        case JournalDocumentAction.open:
          await _openDocument(choice.document!);
        case JournalDocumentAction.openFile:
          await _openJournalFile(choice.folderId);
        case JournalDocumentAction.openRecentPdf:
          final pdf = choice.recentPdf!;
          await _reviewJournalSourcePdf(
            pdf.name.substring(0, pdf.name.length - '.pdf'.length),
            recent: pdf,
            folderId: choice.folderId,
          );
        case JournalDocumentAction.openWordOrPdf:
          await _openJournalFile(choice.folderId, wordAndPdfOnly: true);
        case JournalDocumentAction.viewPdf:
          await _openJournalFile(choice.folderId, viewPdf: true);
        case JournalDocumentAction.create:
          await _openDocument(await repo.create(folderId: choice.folderId));
        case JournalDocumentAction.move:
          if (active == null) return;
          await repo.moveDocument(active.id, choice.folderId);
          final updated = await repo.get(active.id);
          if (mounted && document?.id == active.id) {
            setState(() => document = updated);
          }
        case JournalDocumentAction.export:
          await _exportFolder(choice.folderId);
      }
    } on PlatformException catch (error) {
      _journalMessage(error.message ?? 'Could not open Files. Try again.');
    } on FormatException catch (error) {
      _journalMessage(error.message);
    } catch (error) {
      _journalMessage('Journal could not complete that action: $error');
    }
  }

  void _journalMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _link(JournalContext value) async {
    final active = document;
    if (active == null) return;
    try {
      await repo.link(active.id, value);
      final contexts = await repo.contexts(active.id);
      if (mounted && document?.id == active.id) {
        setState(() => links = contexts);
      }
    } catch (_) {
      _journalMessage('Could not save the link.');
    }
  }

  Future<HashTagSummary?> _pickTag(
    HashTagRepository repository, {
    bool forImport = false,
  }) async {
    final summaries = await repository.loadSummaries();
    if (!mounted) return null;
    final tags = forImport
        ? summaries.where((tag) => tag.count > 0).toList()
        : summaries;
    return showDialog<HashTagSummary>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(forImport ? 'Import #tag list' : 'Existing # tags'),
        content: SizedBox(
          width: 440,
          height: 360,
          child: ListView(
            children: [
              if (tags.isEmpty)
                const ListTile(title: Text('No hashtag lists.')),
              for (final tag in tags)
                ListTile(
                  title: Text(tag.displayLabel),
                  subtitle: Text('${tag.count} existing entries'),
                  onTap: () => Navigator.pop(ctx, tag),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _importTagList(Future<void> Function(String) insert) async {
    final repository = HashTagRepository();
    final noteId = document?.id;
    if (noteId == null || closing || switching) return;
    final tag = await _pickTag(repository, forImport: true);
    if (tag == null || !mounted || document?.id != noteId) return;
    await _showTagEntries(
      repository,
      tag,
      onInsert: (html) async {
        final withPictures = await journalTagListWithPictures(context, html);
        if (!mounted || document?.id != noteId || closing || switching) {
          throw StateError('The Journal note has changed.');
        }
        await insert(withPictures);
      },
    );
  }

  /// #Tags for the open document. Returns true to go on and open a list.
  Future<bool> _documentTags() async {
    final selected = await journalSelectedHtml(editor);
    if (!mounted || !await _flush() || !mounted || document == null) {
      return false;
    }
    final note = document!;
    final html = selected ?? note.html;
    final list = journalReadTagList(html);
    final action = await chooseJournalTagAction(
      context,
      hasSelection: selected != null,
      returning: list.returning ? list.name : null,
    );
    if (!mounted) return false;
    switch (action) {
      case JournalTagAction.open:
        return true;
      case JournalTagAction.sendList:
        await sendJournalTagList(
          context,
          html: html,
          documentTitle: note.title,
        );
      case JournalTagAction.sendEntry:
        await sendToJournalTag(
          context,
          html: html,
          title: note.title,
          what: selected == null ? 'this page' : 'the selection',
        );
      case JournalTagAction.startEntry:
        await editor?.runJavaScript('window.journalToggleTagEntry()');
      case null:
        break;
    }
    return false;
  }

  Future<void> _tags() async {
    if (document != null && !await _documentTags()) return;
    final repository = HashTagRepository();
    final tag = await _pickTag(repository);
    if (tag == null || !mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tag.displayLabel),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'notes'),
            child: const Text('Journal notes linked to this tag'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'existing'),
            child: Text(
              document == null
                  ? 'Read existing tag entries and notes'
                  : 'Read or insert tag entries',
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'notes') {
      await _documents(contextFilter: JournalContext.tag(tag.tag));
    }
    if (action == 'existing' && mounted) {
      await _showTagEntries(repository, tag, onInsert: _tagListInserter());
    }
  }

  /// Inserts a tag list into the open document, pictures included; null
  /// when no document is open.
  Future<void> Function(String html)? _tagListInserter() {
    final noteId = document?.id;
    if (noteId == null) return null;
    return (html) async {
      final controller = editor;
      if (!mounted ||
          document?.id != noteId ||
          closing ||
          switching ||
          controller == null) {
        throw StateError('The Journal editor is unavailable.');
      }
      final withPictures = await journalTagListWithPictures(context, html);
      if (!mounted || document?.id != noteId) return;
      await controller.runJavaScript(
        'window.pasteJournalHtml(${jsonEncode(withPictures)})',
      );
      _journalMessage('Tag list inserted.');
    };
  }

  Future<void> _showTagEntries(
    HashTagRepository repository,
    HashTagSummary tag, {
    Future<void> Function(String)? onInsert,
  }) async {
    await showHashTagDetailPopup(
      context,
      repository: repository,
      tag: tag.tag,
      category: tag.category,
      fontScale: 1,
      onInsertIntoJournal: onInsert,
    );
  }

  Future<void> _promises() async {
    PromiseReturnPosition? selected;
    await showPromisesDialog(
      context,
      returnPosition: promisePosition,
      onOpenPassage: (value) => selected = value,
    );
    if (!mounted || selected == null) return;
    setState(() {
      promisePosition = selected;
      citation = selected!.reference;
      source = 2;
      if (paneMode == JournalPaneMode.journalOnly) {
        paneMode = JournalPaneMode.split;
      }
      phoneSources = true;
    });
    await _documents(
      contextFilter: JournalContext.promise(
        selected!.number,
        selected!.reference,
      ),
    );
  }

  void _showLesson(DateTime day) {
    setState(() {
      lessonDay = lessonDate(day);
      citation = null;
      source = 2;
      if (paneMode == JournalPaneMode.journalOnly) {
        paneMode = JournalPaneMode.split;
      }
      phoneSources = true;
    });
    unawaited(_layout());
  }

  Future<void> _openQuarterly() async {
    _showLesson(DateTime.now());
    final downloads = AdultLessonRepository.instance;
    try {
      await downloads.enableUpdates();
      await downloads.syncIfEnabled();
    } catch (_) {
      // Journal can still read an archived day or download a selected date.
    }
  }

  Future<void> _recover() async {
    final id = document?.id;
    if (id == null || (!await _flush() && failure == null)) return;
    if (_keepsUnsavedWriting(id, _unsavedKept)) return; // flush awaited idle.
    final snapshots = await repo.recovery(id);
    if (!mounted || document?.id != id) return;
    final current = await repo.get(id);
    if (!mounted) return;
    final row = await showJournalVersionHistory(
      context,
      versions: snapshots,
      currentTitle: current.title,
      currentHtml: current.html,
    );
    if (row == null || !mounted || document?.id != id) return;
    final fresh = current; // Apply only over the version shown in the review.
    final snapshot = row['document_snapshot'] as String?;
    final version = snapshot == null
        ? null
        : JournalDocumentFile.decode(snapshot);
    await repo.checkpoint(
      fresh,
      snapshot: (await _documentSnapshot(fresh)).encode(),
    );
    const changedAgain = 'This note changed again. Review Versions again.';
    if ((await repo.get(id)).revision != fresh.revision) {
      return _journalMessage(changedAgain);
    }
    final JournalDocument recovered;
    try {
      recovered = await repo.save(
        fresh,
        title: row['title'] as String,
        html: row['html'] as String,
        position: '{}',
        restoreLinks: version?.links,
        restoreAnnotations: version?.annotations,
        pageSetup: version?.pageSetup ?? JournalDocument.pageSetupFromRow(row),
      );
    } on JournalConflict {
      return _journalMessage(changedAgain);
    }
    final contexts = await repo.contexts(id);
    await saves.idle; // Edits typed during the restore must reach disk first.
    if (_keepsUnsavedWriting(
      id,
      'The version was restored to the note, but your latest writing could not be saved, so Journal kept it open.',
    )) {
      return;
    }
    setState(() {
      _setDocument(recovered);
      links = contexts;
    });
    _journalMessage('Version restored in Journal.');
  }

  static const _unsavedKept =
      'Your latest writing could not be saved, so Journal kept it open.';

  /// Whether the editor holds writing that is not on disk (in the note or its
  /// Conflicting draft), and so must not be replaced; explains when it does.
  /// Call after `await saves.idle` with no further await before replacing.
  bool _keepsUnsavedWriting(String id, String message) {
    if (!mounted || document?.id != id) return true;
    if (saves.latestIsDurable) return false;
    _journalMessage(message);
    return true;
  }

  /// Shows the newer saved note; this session's draft stays in Version History.
  Future<void> _useSavedVersion() async {
    final id = document?.id;
    if (id == null) return;
    _queueSave();
    await saves.idle;
    if (_keepsUnsavedWriting(id, _unsavedKept)) return;
    final saved = await repo.get(id);
    final contexts = await repo.contexts(id);
    await saves.idle; // Edits typed meanwhile must reach disk first.
    if (_keepsUnsavedWriting(id, _unsavedKept)) return;
    setState(() {
      _setDocument(saved);
      links = contexts;
      status = 'Saved on this device';
    });
    _journalMessage(
      'Showing the saved note. Your draft is in Version History.',
    );
  }

  Future<bool> _saveExport(
    Uint8List bytes, {
    required String filename,
    required String extension,
    String dialogTitle = 'Save Document',
    String? originalPath,
    JournalDocument? documentToAssociate,
    JournalDocumentFile? snapshot,
  }) async {
    if (_supportsOriginalFiles &&
        documentToAssociate != null &&
        snapshot != null) {
      final saved = await _journalFiles
          .invokeMapMethod<String, Object?>('saveDocument', {
            'name': filename,
            'bytes': bytes,
            ...await _journalPickerLocation(originalPath: originalPath),
          });
      if (saved == null) return false;
      final original = saved['original'] ?? saved['pending'];
      if (original is! Map) {
        throw PlatformException(
          code: 'journal_saved_without_reference',
          message:
              'The document was saved, but Files did not provide continued access. Your edits remain in Journal.',
        );
      }
      try {
        await repo.recordWordSave(
          documentToAssociate,
          original: jsonEncode(original),
          snapshot: snapshot.encode(),
        );
      } catch (_) {
        throw PlatformException(
          code: 'journal_saved_without_history',
          message:
              'The document was saved, but Journal could not record its file and version history.',
        );
      }
      if (Platform.isMacOS) await _rememberMacFile(original['path']);
      if (original['needsSelection'] == true) {
        await JournalExportFormat.fromName('.$extension').remember();
        if (mounted && document?.id == documentToAssociate.id) {
          final linked = await _connectSavedFile(
            documentToAssociate,
            original.cast<String, Object?>(),
          );
          if (linked != null) {
            _journalMessage('Saved and linked to ${linked['name']}.');
          }
        }
        // This save has already completed; the reconnect dialog reports its outcome.
        return false;
      }
      return true;
    }
    if (Platform.isIOS) {
      return await _journalFiles.invokeMethod<bool>('save', {
            'name': filename,
            'bytes': bytes,
          }) ??
          false;
    }
    final desktop = Platform.isMacOS || Platform.isWindows || Platform.isLinux;
    final path = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      initialDirectory: await JournalFileLocations.pickerDirectory(),
      fileName: filename,
      type: FileType.custom,
      allowedExtensions: [extension],
      bytes: desktop ? null : bytes,
    );
    if (path == null) return false;
    if (desktop) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    try {
      await JournalFileLocations.rememberSavedFile(path);
    } catch (_) {
      // The file is saved even if its folder cannot be remembered.
    }
    return true;
  }

  Future<void> _openJournalFile(
    int? folderId, {
    bool wordAndPdfOnly = false,
    bool viewPdf = false,
  }) async {
    final ({File file, String name})? selection;
    String? wordOriginal;
    Uint8List? wordBytes;
    if (_supportsOriginalFiles) {
      final opened = await _journalFiles.invokeMapMethod<String, Object?>(
        wordAndPdfOnly || viewPdf ? 'openWordOrPdf' : 'open',
        {
          ...await _journalPickerLocation(opening: true),
          if (viewPdf) 'extension': 'pdf',
        },
      );
      final path = opened?['path'] as String?;
      final original = opened?['original'];
      wordBytes = opened?['bytes'] as Uint8List?;
      if (original is Map) wordOriginal = jsonEncode(original);
      final file = path == null ? null : File(path);
      selection = file == null
          ? null
          : (file: file, name: file.uri.pathSegments.last);
    } else {
      selection = await pickJournalImportFile(
        pdfOnly: viewPdf,
        wordAndPdfOnly: wordAndPdfOnly,
      );
    }
    if (selection == null || !mounted) return;
    final (:file, :name) = selection;
    final lowerName = name.toLowerCase();
    if ((Platform.isMacOS || Platform.isIOS || Platform.isAndroid) &&
        lowerName.endsWith('.pdf')) {
      final title = name.substring(0, name.length - '.pdf'.length);
      await _reviewJournalSourcePdf(title, file: file, folderId: folderId);
      return;
    }
    final isWord = lowerName.endsWith('.docx');
    if (Platform.isIOS && !_journalOpens(lowerName)) {
      await _journalFiles.invokeMethod<void>('preview', file.path);
      return;
    }
    await _importJournalFile(
      file,
      name,
      folderId,
      isWord: isWord,
      wordOriginal: wordOriginal,
      wordBytes: wordBytes,
    );
  }

  Future<void> _importJournalFile(
    File file,
    String name,
    int? folderId, {
    required bool isWord,
    String? wordOriginal,
    Uint8List? wordBytes,
  }) async {
    final ({JournalDocumentFile document, bool converted}) imported;
    try {
      imported = await decodeJournalImportFileWithConversion(
        file,
        name,
        isWord: isWord,
        wordBytes: wordBytes,
      );
    } on FormatException {
      if (!Platform.isIOS || !name.toLowerCase().endsWith('.json')) rethrow;
      if (mounted) await _journalFiles.invokeMethod<void>('preview', file.path);
      return;
    }
    if (!mounted ||
        (imported.converted &&
            !await confirmWordImportFile(
              context,
              name,
              file,
              bytes: wordBytes,
            ))) {
      return;
    }
    if (!mounted || !await _flush() || !mounted) return;
    final saved = imported.document;
    final linkedOriginal = imported.converted ? null : wordOriginal;
    final note = await repo.create(
      title: saved.title,
      html: saved.html,
      position: saved.position,
      folderId: folderId,
      links: saved.links,
      annotations: saved.annotations,
      wordOriginal: linkedOriginal,
      originalSnapshot: linkedOriginal == null ? null : saved.encode(),
      pageSetup: saved.pageSetup,
    );
    if (mounted) await _openDocument(note);
    try {
      await JournalFileLocations.rememberOpenedFile(file.path);
    } catch (_) {
      _journalMessage('File opened. Could not remember its folder.');
    }
  }

  Future<void> _openPdfNote(
    String sourceTitle,
    EditablePdfText editable,
    int? folderId,
  ) async {
    final note = await repo.create(
      title: sourceTitle,
      html: editable.html,
      folderId: folderId,
    );
    if (!mounted) return;
    await _openDocument(note);
    final skipped = editable.pagesWithoutText;
    if (skipped == 1) {
      _journalMessage('One page had no selectable text.');
    } else if (skipped > 1) {
      _journalMessage('$skipped pages had no selectable text.');
    }
  }

  Future<void> _reviewJournalSourcePdf(
    String sourceTitle, {
    File? file,
    RecentPdf? recent,
    required int? folderId,
  }) async {
    assert((file == null) != (recent == null));
    if (openingPdf || !await _flush() || !mounted || openingPdf) return;
    setState(() => openingPdf = true);
    try {
      final destination = document?.id;
      final sourcePath = file?.path ?? recent!.path;
      final linkedId = await PdfSourceDocumentStore.load(sourcePath);
      String? requestedSource;
      if (!mounted) return;
      final reviewed = await reviewPdf(
        context,
        title: sourceTitle,
        file: file,
        recent: recent,
        editingDocumentId: linkedId,
        onEditDocument: linkedId == null
            ? null
            : (readerContext, reading) async {
                final source = await repo.get(linkedId);
                if (!readerContext.mounted) return false;
                await PdfReadingStore('journal:${source.id}').save(reading);
                requestedSource = source.id;
                return true;
              },
        allowInsert: editor != null,
        rememberJournalLocation: true,
      );
      if (!mounted || reviewed == null) return;
      if (requestedSource != null) {
        if (document?.id != requestedSource) {
          await _openDocument(await repo.get(requestedSource!));
        }
        await _activateDocumentEditing();
        return;
      }
      if (reviewed.editableText case final editable?) {
        await _openPdfNote(sourceTitle, editable, folderId);
      } else if (reviewed.quote case final quote?) {
        if (document?.id == destination) {
          await editor?.runJavaScript(
            'window.pasteJournalText(${jsonEncode(quote)})',
          );
        }
      } else if (reviewed.saved) {
        _journalMessage('PDF copy saved.');
      }
    } finally {
      if (mounted) setState(() => openingPdf = false);
    }
  }

  Future<void> _activateDocumentEditing() async {
    _editWhenReady = true;
    final controller = editor;
    if (controller != null) {
      if (journalIsCompleteHtml(currentHtml)) {
        await controller.runJavaScript('window.setJournalTyping?.(true)');
      }
      _editWhenReady = false;
    }
  }

  Future<void> _readDocumentPdf() async {
    if (exporting ||
        openingPdf ||
        document == null ||
        !await _flush() ||
        !mounted) {
      return;
    }
    final note = document!;
    setState(() => openingPdf = true);
    try {
      final sourceDocumentName = journalReadSourceName(
        await repo.wordOriginal(note.id),
      );
      final bytes = await renderJournalReadPreview(
        note,
        await _documentSnapshot(note),
        editor,
      );
      if (!mounted || document?.id != note.id) return;
      var editRequested = false;
      await reviewPdf(
        context,
        title: note.title,
        bytes: bytes,
        editingDocumentId: note.id,
        documentReadPreview: true,
        sourceDocumentName: sourceDocumentName,
        onEditDocument: (_, _) async {
          editRequested = true;
          return true;
        },
      );
      if (editRequested && mounted) await _activateDocumentEditing();
    } catch (error) {
      _journalMessage('Could not refresh the reading view: $error');
    } finally {
      if (mounted) setState(() => openingPdf = false);
    }
  }

  Future<JournalDocumentFile> _documentSnapshot(JournalDocument note) =>
      journalDocumentSnapshot(repo, note);

  Future<void> _saveJournalAsWord(
    JournalDocument note, {
    required String filename,
    String? originalPath,
  }) async {
    final snapshot = await _documentSnapshot(note);
    final bytes = await JournalWordFile.encode(snapshot);
    if (!mounted) return;
    if (await _saveExport(
      bytes,
      filename: filename,
      extension: 'docx',
      dialogTitle: 'Save Word Document',
      originalPath: originalPath,
      documentToAssociate: note,
      snapshot: snapshot,
    )) {
      await JournalExportFormat.word.remember();
      _journalMessage('Word document saved.');
    }
  }

  Future<void> _chooseDefaultSaveFormat() async {
    try {
      final current = await JournalSavePreference.load();
      if (!mounted) return;
      final selected = await showDialog<JournalSavePreference>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Default Save Format'),
          children: [
            for (final option in JournalSavePreference.values)
              ListTile(
                title: Text(option.label),
                trailing: option == current ? const Icon(Icons.check) : null,
                selected: option == current,
                onTap: () => Navigator.pop(dialogContext, option),
              ),
          ],
        ),
      );
      if (selected == null || selected == current) return;
      await selected.save();
      _journalMessage('Default save format set to ${selected.label}.');
    } catch (error) {
      _journalMessage('Could not set the default save format: $error');
    }
  }

  Future<void> _exportFolder(int? folderId) async {
    final export = await JournalFolderExport.prepare(repo, folderId: folderId);
    if (!mounted) return;
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      final directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Choose where to save Journal folders',
        initialDirectory: await JournalFileLocations.pickerDirectory(),
      );
      if (directory == null) return;
      final saved = await export.writeTo(Directory(directory));
      try {
        await JournalFileLocations.rememberSavedDirectory(directory);
      } catch (_) {
        // The folders are saved even if the location cannot be remembered.
      }
      _journalMessage('Saved ${saved.path}');
    } else if (await _saveExport(
      Uint8List.fromList(export.toZip()),
      filename: '${export.name}.zip',
      extension: 'zip',
    )) {
      _journalMessage('Journal folders exported.');
    }
  }

  Future<({JournalExportFormat format, String filename, bool existing})?>
  _chooseExportFormat({
    required bool saveAs,
    required bool saveDocument,
    String? originalName,
  }) async {
    var format = await JournalSavePreference.defaultFormat();
    var filename = journalExportName(title.text, fallback: 'Journal');
    if (!mounted) return null;
    final writingFile = saveAs || saveDocument;
    final macSave = Platform.isMacOS && writingFile;
    final pickExisting = Platform.isIOS && writingFile;
    return showDialog<
      ({JournalExportFormat format, String filename, bool existing})
    >(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            saveDocument
                ? 'Save Document'
                : saveAs
                ? 'Save As'
                : 'Export Journal',
          ),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!macSave) ...[
                  TextFormField(
                    initialValue: filename,
                    decoration: const InputDecoration(labelText: 'File name'),
                    onChanged: (value) => update(() => filename = value),
                  ),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<JournalExportFormat>(
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'File format'),
                  items: [
                    for (final option in JournalExportFormat.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) update(() => format = value);
                  },
                ),
                if (macSave) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Choose the name and folder in the Mac save dialog. '
                    'If the file exists, macOS will ask before replacing it.',
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            if (pickExisting)
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext, (
                  format: format,
                  filename: filename,
                  existing: true,
                )),
                child: const Text('Replace existing file…'),
              ),
            FilledButton(
              onPressed: filename.trim().isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, (
                      format: format,
                      existing: false,
                      filename:
                          macSave &&
                              originalName != null &&
                              originalName.toLowerCase().endsWith(
                                '.${format.extension}',
                              )
                          ? originalName
                          : journalExportFileName(
                              filename,
                              extension: format.extension,
                            ),
                    )),
              child: Text(
                macSave
                    ? 'Save…'
                    : (pickExisting ? 'Create new file…' : 'Continue'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<Map<String, Object?>?> _connectSavedFile(
    JournalDocument note,
    Map<String, Object?> receipt,
  ) async {
    final name = receipt['name'] as String;
    final select = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect saved file'),
        content: Text(
          'Files accepted “$name”. Select the saved file once so Save can update it next time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Select saved file…'),
          ),
        ],
      ),
    );
    if (select != true || !mounted || document?.id != note.id) return null;
    final selected = await _journalFiles
        .invokeMapMethod<String, Object?>('chooseOriginalDocument', {
          'extension': name.split('.').last.toLowerCase(),
          ...await _journalPickerLocation(opening: true),
        });
    if (selected == null || !mounted || document?.id != note.id) return null;
    if (selected['fingerprint'] != receipt['fingerprint']) {
      _journalMessage(
        'This file differs from the saved copy. Select the saved copy, or use Save As to replace another file.',
      );
      return null;
    }
    if (!await repo.reconnectSavedFile(
      note.id,
      jsonEncode(receipt),
      jsonEncode(selected),
    )) {
      return null;
    }
    return selected;
  }

  Future<bool> _saveToOriginal(
    JournalDocument note,
    Map<String, Object?> original, {
    bool confirmReplacement = true,
  }) async {
    final name = original['name'] as String;
    final fileFormat = JournalExportFormat.fromName(name);
    final isPdf = fileFormat == JournalExportFormat.pdf;
    final isHtml = fileFormat == JournalExportFormat.html;
    final isWord = fileFormat == JournalExportFormat.word;
    final replace =
        !confirmReplacement ||
        await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('Replace original ${fileFormat.shortName} file?'),
                content: Text(
                  'Replace “$name” with your current Journal document? '
                  '${switch (fileFormat) {
                    JournalExportFormat.pdf => '',
                    JournalExportFormat.html => journalIsCompleteHtml(note.html) ? '' : 'Some HTML page layout may change. ',
                    JournalExportFormat.word => 'Some Word formatting may change. ',
                    JournalExportFormat.rtf => 'Some formatting may change. ',
                    JournalExportFormat.text => 'A text file keeps only the words; formatting and pictures are left out. ',
                  }}'
                  'If you cancel, your edits stay in Journal.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Replace'),
                  ),
                ],
              ),
            ) ==
            true;
    if (!replace || !mounted || document?.id != note.id) return false;
    final file = await _documentSnapshot(note);
    final bytes = !isWord
        ? await fileFormat.render(
            isPdf || isHtml
                ? await layoutJournalPictures(
                    editor,
                    journalDocumentHtml(
                      note,
                      file.links,
                      annotations: file.annotations,
                    ),
                  )
                : journalDocumentHtml(
                    note,
                    file.links,
                    annotations: file.annotations,
                  ),
            title: note.title,
            pageSetup: note.pageSetup,
          )
        : await JournalWordFile.encode(file);
    if (!mounted || document?.id != note.id) return false;
    final updated = await _journalFiles.invokeMapMethod<String, Object?>(
      'replaceOriginalDocument',
      {'original': original, 'bytes': bytes},
    );
    if (updated == null) return false;
    try {
      await repo.recordWordSave(
        note,
        original: jsonEncode(updated),
        snapshot: file.encode(),
      );
    } catch (_) {
      _journalMessage(
        'Original updated. Journal could not record its version history.',
      );
      return false;
    }
    if (updated['path'] case final String path when Platform.isMacOS) {
      try {
        await JournalFileLocations.rememberOpenedFile(path);
        await JournalFileLocations.rememberSavedFile(path);
      } catch (_) {
        // The saved document reference still holds the destination.
      }
    }
    await fileFormat.remember();
    _journalMessage('Updated $name.');
    return true;
  }

  Future<void> _export({
    bool print = false,
    bool saveAs = false,
    bool save = false,
    bool chooseOriginal = false,
  }) async {
    if (exporting) return;
    setState(() => exporting = true);
    try {
      Map<String, Object?>? original;
      if ((save || chooseOriginal || (Platform.isMacOS && saveAs)) &&
          _supportsOriginalFiles) {
        final id = document?.id;
        if (id == null || !await _flush() || !mounted || document?.id != id) {
          return;
        }
        final savedOriginal = chooseOriginal && !Platform.isMacOS
            ? null
            : await repo.wordOriginal(id);
        final savedReference = savedOriginal == null
            ? null
            : (jsonDecode(savedOriginal) as Map).cast<String, Object?>();
        if (!mounted || document?.id != id) return;
        original = chooseOriginal
            ? await _journalFiles.invokeMapMethod<String, Object?>(
                'chooseOriginalDocument',
                await _journalPickerLocation(
                  opening: true,
                  originalPath: savedReference?['path'] as String?,
                ),
              )
            : savedReference;
        if (!mounted || document?.id != id) return;
        if ((save || chooseOriginal) && original != null) {
          final target = original['needsSelection'] == true
              ? await _connectSavedFile(document!, original)
              : original;
          if (target != null && mounted && document?.id == id) {
            await _saveToOriginal(document!, target);
          }
          return;
        }
        if (chooseOriginal) return;
      }
      final writingFile = saveAs || save;
      final originalPath = original?['path'] as String?;
      final choice = print
          ? null
          : await _chooseExportFormat(
              saveAs: saveAs,
              saveDocument: save,
              originalName: original?['name'] as String?,
            );
      if (!print && choice == null) return;
      final format = choice?.format;
      if (!mounted || !await _flush() || document == null || !mounted) return;
      final note = document!;
      if (choice?.existing == true) {
        final selected = await _journalFiles.invokeMapMethod<String, Object?>(
          'chooseOriginalDocument',
          {'extension': format!.extension, ...await _journalPickerLocation()},
        );
        if (selected != null && mounted && document?.id == note.id) {
          await _saveToOriginal(note, selected);
        }
        return;
      }
      if (writingFile && format == JournalExportFormat.word) {
        await _saveJournalAsWord(
          note,
          filename: choice!.filename,
          originalPath: originalPath,
        );
        return;
      }
      final exportHtml = journalDocumentHtml(
        note,
        await repo.contexts(note.id),
        annotations: await repo.lessonAnnotations(note.id),
      );
      final html =
          print ||
              format == JournalExportFormat.pdf ||
              format == JournalExportFormat.html
          ? await layoutJournalPictures(editor, exportHtml)
          : exportHtml;
      if (!mounted) return;
      if (print && (Platform.isMacOS || Platform.isIOS || Platform.isAndroid)) {
        return await journalPrint(note, html, stillShowing: () => mounted);
      }
      final exportFormat = format!;
      final filename = choice!.filename;
      final bytes = await exportFormat.render(
        html,
        title: note.title,
        pageSetup: note.pageSetup,
      );
      if (!mounted) return;
      if (exportFormat == JournalExportFormat.pdf &&
          Platform.isMacOS &&
          !writingFile) {
        final reviewed = await reviewPdf(
          context,
          title: note.title,
          bytes: bytes,
          rememberJournalLocation: true,
          editingDocumentId: note.id,
          onEditDocument: (_, _) async {
            _editWhenReady = true;
            return true;
          },
        );
        if (_editWhenReady && mounted) await _activateDocumentEditing();
        if (reviewed?.saved == true && mounted) {
          await exportFormat.remember();
          _journalMessage('Journal exported as PDF.');
        }
        return;
      }
      if (mounted &&
          await _saveExport(
            bytes,
            filename: filename,
            extension: exportFormat.extension,
            originalPath: originalPath,
            documentToAssociate: writingFile ? note : null,
            snapshot: writingFile ? await _documentSnapshot(note) : null,
          )) {
        await exportFormat.remember();
        _journalMessage('Journal exported as ${exportFormat.label}.');
      }
    } on PlatformException catch (error) {
      _journalMessage(error.message ?? 'Could not save the document.');
    } catch (error) {
      _journalMessage(
        save || saveAs || chooseOriginal
            ? 'Could not save: $error'
            : 'Export failed: $error',
      );
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  bool get _isEditingTitle =>
      titleFocus.hasFocus && !editorOwnsInput && !closing && !switching;

  Future<void> _pasteTitle() async {
    if (!_isEditingTitle) return;
    final noteId = document?.id;
    final previous = title.value;
    String? pasted;
    try {
      pasted = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      if (mounted && _isEditingTitle) {
        _journalMessage('Could not paste the title.');
      }
      return;
    }
    if (!mounted ||
        !_isEditingTitle ||
        document?.id != noteId ||
        title.value != previous ||
        pasted == null ||
        pasted.isEmpty) {
      return;
    }
    if (RegExp(r'[\r\n\u2028\u2029]').hasMatch(pasted)) {
      _journalMessage('Paste multiple lines in the note body.');
      return;
    }
    final selection = previous.selection;
    final start = selection.isValid ? selection.start : previous.text.length;
    final end = selection.isValid ? selection.end : start;
    title.value = TextEditingValue(
      text: previous.text.replaceRange(start, end, pasted),
      selection: TextSelection.collapsed(offset: start + pasted.length),
    );
    _queueSave();
  }

  // While a document is open its name sits in the top bar, so no separate
  // header row takes writing space. The row returns only when the top bar is
  // hidden (phone typing).
  bool _titleInAppBar = false;

  Widget _titleField({bool compact = false}) => Actions(
    actions: {
      PasteTextIntent: CallbackAction<PasteTextIntent>(
        onInvoke: (_) => unawaited(_pasteTitle()),
      ),
    },
    child: TextField(
      controller: title,
      focusNode: titleFocus,
      readOnly: closing,
      textAlign: compact ? TextAlign.center : TextAlign.start,
      style: compact
          ? Theme.of(context).appBarTheme.titleTextStyle ??
                Theme.of(context).textTheme.titleLarge
          : Theme.of(context).textTheme.headlineSmall,
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.zero,
        // Always floated: the field never needs to reserve the extra
        // line-height a label normally animates through on focus, which was
        // most of this header's height on a short screen.
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelText: compact ? null : 'Document name',
        hintText: 'Untitled note',
      ),
      onTapAlwaysCalled: true,
      onTap: () => editorOwnsInput = false,
      onChanged: (_) => _queueSave(),
      inputFormatters: [
        TextInputFormatter.withFunction(
          (previous, next) => _isEditingTitle ? next : previous,
        ),
      ],
      contextMenuBuilder: (context, state) =>
          AdaptiveTextSelectionToolbar.buttonItems(
            anchors: state.contextMenuAnchors,
            buttonItems: [
              for (final item in state.contextMenuButtonItems)
                if (item.type == ContextMenuButtonType.paste)
                  item.copyWith(
                    onPressed: () {
                      state.hideToolbar();
                      unawaited(_pasteTitle());
                    },
                  )
                else
                  item,
            ],
          ),
    ),
  );

  Widget _writer({required bool keyboardWriting}) {
    final active = document;
    if (active == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No document open',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _browseDocuments,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Open'),
                ),
                OutlinedButton(
                  onPressed: _newNote,
                  child: const Text('New note'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        if (!_titleInAppBar &&
            !journalFocus &&
            (!keyboardWriting || (titleFocus.hasFocus && !editorOwnsInput)))
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: _titleField(),
          ),
        Expanded(
          key: const ValueKey('journal-writing-area'),
          child: AbsorbPointer(
            absorbing: closing || pageSetupOpen,
            child: JournalEditor(
              key: ValueKey('${active.id}:$editorGeneration'),
              document: active,
              keyboardWriting: keyboardWriting,
              onReady: (value) {
                editor = value;
                if (value != null && _editWhenReady) {
                  unawaited(_activateDocumentEditing());
                }
              },
              onChanged: _changed,
              onInteraction: () {
                if (!editorOwnsInput && titleFocus.hasFocus) {
                  setState(() => editorOwnsInput = true);
                } else {
                  editorOwnsInput = true;
                }
              },
              onImportTagList: _importTagList,
              onPageSetup: _changePageSetup,
              onFileCommand: _fileCommand,
              onPageLayoutChanged: (update) {
                if (!switching && !closing && document?.id == active.id) {
                  _queueSave(updatePageSetup: update);
                }
              },
              onFocusChanged: (value) {
                if (mounted && journalFocus != value) {
                  setState(() => journalFocus = value);
                }
              },
            ),
          ),
        ),
        if (!keyboardWriting || failure != null || openingPdf)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Icon(
                  failure == null
                      ? Icons.cloud_done_outlined
                      : Icons.error_outline,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    openingPdf ? 'Opening PDF in Journal…' : status,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (conflictDraftId != null) ...[
                  TextButton(
                    onPressed: _recover,
                    child: const Text('Review Versions'),
                  ),
                  TextButton(
                    onPressed: _useSavedVersion,
                    child: const Text('Use Saved Version'),
                  ),
                ] else if (failure != null)
                  TextButton(
                    onPressed: () {
                      setState(() => failure = null);
                      _queueSave();
                    },
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ),
        if (failure != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: SelectableText(failure!),
          ),
      ],
    );
  }

  void _showDictionary() {
    FocusScope.of(context).unfocus();
    setState(() {
      source = 3;
      if (paneMode == JournalPaneMode.journalOnly) {
        paneMode = JournalPaneMode.split;
      }
      phoneSources = true;
    });
    unawaited(_layout());
  }

  void _selectSource(int index) {
    setState(() => source = index);
    unawaited(_layout());
  }

  Widget _sources({required bool compactLessonReading}) {
    openedSources.add(source);
    return Column(
      children: [
        if (!compactLessonReading)
          JournalSourceTabs(
            selected: source,
            showingPromise: citation != null,
            onSelected: _selectSource,
          ),
        Expanded(
          child: IndexedStack(
            index: source,
            children: [
              for (int index = 0; index < 2; index++)
                openedSources.contains(index)
                    ? Navigator(
                        key: sourceNavigators[index],
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => index == 0
                              ? BibleExplorerScreen(
                                  themeMode: widget.themeMode,
                                  onThemeChanged: widget.onThemeChanged,
                                  showJournalShortcut: false,
                                )
                              : LibraryScreen(
                                  compactSourcePane: true,
                                  themeMode: widget.themeMode,
                                  onThemeChanged: widget.onThemeChanged,
                                ),
                        ),
                      )
                    : const SizedBox(),
              if (!openedSources.contains(2))
                const SizedBox()
              else if (citation case final reference?)
                ListView(
                  key: ValueKey(reference),
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (promisePosition case final promise?)
                      TextButton(
                        onPressed: () => _documents(
                          contextFilter: JournalContext.promise(
                            promise.number,
                            reference,
                          ),
                        ),
                        child: const Text('Linked notes'),
                      ),
                    _JournalPassage(reference: reference),
                  ],
                )
              else
                _quarterly(),
              if (openedSources.contains(3))
                const DictionaryLookupPanel()
              else
                const SizedBox(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _quarterly() {
    final lesson = JournalContext.lesson(lessonDay);
    return JournalLessonSource(
      key: ValueKey(lesson.key),
      date: lessonDay,
      textScale: _lessonTextScale,
      onTextScaleChanged: (scale) => setState(() => _lessonTextScale = scale),
      documentId: document?.id,
      onDateChanged: _showLesson,
      linked: links.any((link) => link.key == lesson.key),
      onNotes: () => _documents(contextFilter: lesson),
      onLink: () => _link(lesson),
      onAnnotationSaved: (id) async {
        final updated = await repo.contexts(id);
        if (mounted && document?.id == id) {
          setState(() => links = updated);
        }
      },
    );
  }

  Future<void> _newNote() async {
    if (!await _flush() || !mounted) return;
    await _openDocument(await repo.create(folderId: document?.folderId));
  }

  void _setPaneMode(JournalPaneMode mode) {
    FocusScope.of(context).unfocus();
    setState(() {
      paneMode = mode;
      phoneSources = mode == JournalPaneMode.sourcesOnly;
    });
    unawaited(_layout());
  }

  Widget _saveButton() => JournalSaveButton(
    enabled: !openingPdf && !exporting && !closing && document != null,
    onSave: () => unawaited(_export(save: true)),
  );

  Widget _toolbar() => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: LayoutBuilder(
      builder: (context, size) {
        final wideMac =
            Theme.of(context).platform == TargetPlatform.macOS &&
            size.maxWidth >= 1100;
        final actions = _journalActions();
        final actionStyle = wideMac
            ? TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                iconSize: 18,
              )
            : null;
        final controls = [
          if (Platform.isMacOS && document != null)
            DocumentViewSwitch(
              mode: DocumentViewMode.edit,
              busy: openingPdf || exporting || closing,
              onRead: _readDocumentPdf,
              onEdit: _activateDocumentEditing,
            ),
          TextButton.icon(
            onPressed: _browseDocuments,
            icon: const Icon(Icons.folder_open),
            label: const Text('Open'),
          ),
          TextButton(onPressed: _tags, child: const Text('# Tags')),
          PromisesButton(onPressed: _promises),
          IconButton(
            tooltip: 'Sabbath School Lesson',
            onPressed: _openQuarterly,
            icon: const ReaderToolbarBadge(child: Text('L')),
          ),
          IconButton(
            tooltip: 'New note',
            onPressed: _newNote,
            icon: const Icon(Icons.note_add_outlined),
          ),
          _saveButton(),
          if (wideMac)
            for (final entry in JournalMenuEntry.flatten(actions))
              Tooltip(
                message: entry.tip,
                waitDuration: const Duration(milliseconds: 700),
                child: TextButton.icon(
                  onPressed: closing ? null : entry.run,
                  style: actionStyle,
                  icon: Icon(entry.icon),
                  label: Text(entry.label),
                ),
              )
          else
            JournalFileMenu(entries: actions, enabled: !closing),
        ];
        return Row(
          children: [
            Expanded(
              child: wideMac
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: controls,
                      ),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(children: controls),
                    ),
            ),
            if (size.maxWidth >= JournalWorkspaceLayout.splitViewMinWidth)
              // The enclosing SafeArea skips the right inset (it's unused on
              // ordinary phones/tablets), but a device with a real right-side
              // system inset here — e.g. an unfolded Duo's status cluster —
              // would otherwise collide with these trailing icons.
              SafeArea(
                left: false,
                top: false,
                bottom: false,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: paneMode == JournalPaneMode.sourcesOnly
                          ? 'Show Journal'
                          : 'Hide Journal',
                      isSelected: paneMode == JournalPaneMode.sourcesOnly,
                      onPressed: () => _setPaneMode(
                        paneMode == JournalPaneMode.sourcesOnly
                            ? JournalPaneMode.split
                            : JournalPaneMode.sourcesOnly,
                      ),
                      icon: Transform.flip(
                        flipX: true,
                        child: const Icon(Icons.vertical_split_outlined),
                      ),
                    ),
                    IconButton(
                      tooltip: paneMode == JournalPaneMode.journalOnly
                          ? 'Show sources'
                          : 'Hide sources',
                      isSelected: paneMode == JournalPaneMode.journalOnly,
                      onPressed: () => _setPaneMode(
                        paneMode == JournalPaneMode.journalOnly
                            ? JournalPaneMode.split
                            : JournalPaneMode.journalOnly,
                      ),
                      icon: const Icon(Icons.vertical_split_outlined),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );

  Future<void> _changePageSetup() async {
    final note = document;
    if (note == null || closing || switching || exporting || pageSetupOpen) {
      return;
    }
    final controller = editor;
    setState(() => pageSetupOpen = true);
    JournalPageSetup? setup;
    try {
      await _lockEditorForPageSetup(controller, true);
      if (!mounted || document?.id != note.id || closing || switching) return;
      setup = await showJournalPageSetup(context, note.pageSetup);
    } finally {
      await _lockEditorForPageSetup(controller, false);
      if (mounted) setState(() => pageSetupOpen = false);
    }
    if (setup == null ||
        setup == note.pageSetup ||
        !mounted ||
        document?.id != note.id ||
        !await _flush() ||
        !mounted ||
        document?.id != note.id ||
        closing ||
        switching ||
        exporting) {
      return;
    }
    _queueSave(pageSetup: setup);
    await saves.idle;
  }

  Future<void> _lockEditorForPageSetup(
    WebViewController? controller,
    bool locked,
  ) async {
    // A native WebView can receive input outside Flutter's modal hit testing.
    final fallbackStyle = jsonEncode(locked ? 'none' : '');
    try {
      await controller?.runJavaScript('''
        if ('inert' in document.body) {
          document.body.inert = $locked;
        } else {
          document.body.style.pointerEvents = $fallbackStyle;
          document.body.style.webkitUserSelect = $fallbackStyle;
          if ($locked) document.activeElement?.blur();
        }
      ''');
    } on PlatformException catch (error) {
      debugPrint('Journal Page Setup input lock: $error');
    }
  }

  List<JournalMenuEntry> _journalActions() => journalMenuEntries(
    hasDocument: document != null,
    canSaveToExisting: _supportsOriginalFiles,
    canPrint: Platform.isMacOS || Platform.isIOS || Platform.isAndroid,
    busy: exporting,
    switching: switching,
    onClose: () => unawaited(_closeDocument()),
    onMove: () => unawaited(_browseDocuments(moving: true)),
    onSaveToExisting: () => unawaited(_export(chooseOriginal: true)),
    onSaveAs: () => unawaited(_export(saveAs: true)),
    onExport: () => unawaited(_export()),
    onPageSetup: () => unawaited(_changePageSetup()),
    onPrint: () => unawaited(_export(print: true)),
    onHistory: () => unawaited(_recover()),
    onDefaultFormat: () => unawaited(_chooseDefaultSaveFormat()),
  );

  /// Runs a keyboard command from the page or the toolbar, when the
  /// matching button could run now.
  void _fileCommand(JournalFileCommand command) {
    if (closing || openingPdf || !_canRun(command)) return;
    final Future<void> Function()? action = switch (command) {
      JournalFileCommand.save => () => _export(save: true),
      JournalFileCommand.saveAs => () => _export(saveAs: true),
      JournalFileCommand.print => () => _export(print: true),
      JournalFileCommand.close => _closeDocument,
      JournalFileCommand.open => _browseDocuments,
      JournalFileCommand.newNote => _newNote,
      _ => null,
    };
    if (action != null) unawaited(action());
  }

  /// Saving, printing and closing need an open document and no save
  /// already under way.
  bool _canRun(JournalFileCommand command) {
    const needsDocument = {
      JournalFileCommand.save,
      JournalFileCommand.saveAs,
      JournalFileCommand.print,
      JournalFileCommand.close,
    };
    if (!needsDocument.contains(command)) return true;
    if (document == null || exporting) return false;
    if (command == JournalFileCommand.print) return _journalPrints;
    return command != JournalFileCommand.close || !switching;
  }

  /// The bar above the Journal: its name, the open document's name, and
  /// the theme and Dictionary buttons.
  PreferredSizeWidget _appBar() => AppBar(
    // Like Word: the section name stays at the left and the
    // open document's name is centred in the same bar.
    // A phone-width bar shows only the document name.
    title: _titleInAppBar
        ? LayoutBuilder(
            builder: (context, bar) => Row(
              children: [
                if (bar.maxWidth >= 320) ...[
                  Text(widget.lessonOnly ? 'Sabbath School' : 'Journal'),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Semantics(
                        label: 'Document name',
                        child: _titleField(compact: true),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        : Text(widget.lessonOnly ? 'Sabbath School' : 'Journal'),
    actions: [
      if (!widget.lessonOnly) ...[
        IconButton(
          tooltip: widget.themeMode == AppThemeMode.night
              ? 'Switch to day mode'
              : 'Switch to night mode',
          onPressed: () => widget.onThemeChanged(
            widget.themeMode == AppThemeMode.night
                ? AppThemeMode.sepia
                : AppThemeMode.night,
          ),
          icon: Icon(
            widget.themeMode == AppThemeMode.night
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton.icon(
            onPressed: loading || closing ? null : _showDictionary,
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Dictionary'),
          ),
        ),
      ],
    ],
  );

  /// While writing full screen on the Mac: Read and Edit, the document's
  /// name, and Save.
  Widget _macEditingBar() => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: SizedBox(
      height: 44,
      child: Row(
        children: [
          DocumentViewSwitch(
            mode: DocumentViewMode.edit,
            busy: openingPdf || exporting || closing,
            onRead: _readDocumentPdf,
            onEdit: _activateDocumentEditing,
          ),
          Expanded(
            child: Text(
              title.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          _saveButton(),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final platform = Theme.of(context).platform;
    final writerVisible = size.width >= JournalWorkspaceLayout.splitViewMinWidth
        ? paneMode != JournalPaneMode.sourcesOnly
        : !phoneSources;
    final compactLessonReading =
        !widget.lessonOnly &&
        !writerVisible &&
        source == 2 &&
        citation == null &&
        useCompactJournalLessonLayout(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // shortestSide<600 catches every ordinary iPhone in either orientation,
    // but a device whose screen is wide and short at once — an unfolded Duo
    // in landscape, say — can have a shortest side past that and still have
    // almost no height left once the keyboard rises. Collapse the chrome
    // there too, judged on what's actually left to write in.
    final tightForKeyboard = size.height - keyboardInset < 520;
    final keyboardWriting =
        (platform == TargetPlatform.iOS ||
            platform == TargetPlatform.android) &&
        (size.shortestSide < 600 || tightForKeyboard) &&
        document != null &&
        !widget.lessonOnly &&
        (journalFocus || writerVisible) &&
        keyboardInset > 0;
    // Desktop editing retains document actions and navigation while typing.
    final hideChrome =
        keyboardWriting ||
        (platform != TargetPlatform.macOS && journalFocus && document != null);
    _titleInAppBar = !hideChrome && document != null && !loading;

    return JournalFileShortcuts(
      onCommand: _fileCommand,
      child: PopScope(
        canPop: document == null,
        onPopInvokedWithResult: (didPop, _) async {
          if (!didPop) await _closeDocument(leaveJournal: true);
        },
        child: StudyNoteEditorScope(
          openNote: _openDocument,
          child: Scaffold(
            appBar: compactLessonReading
                ? journalLessonReadingAppBar(
                    onWrite: () => _setPaneMode(JournalPaneMode.journalOnly),
                    onSourceSelected: _selectSource,
                  )
                : hideChrome
                ? null
                : _appBar(),
            body: SafeArea(
              top: keyboardWriting,
              left: compactLessonReading,
              right: compactLessonReading,
              bottom: Platform.isAndroid,
              child: loading
                  ? Center(
                      child: failure == null
                          ? const CircularProgressIndicator()
                          : Text(failure!),
                    )
                  : widget.lessonOnly
                  ? _quarterly()
                  : Column(
                      children: [
                        if (!hideChrome && !compactLessonReading) _toolbar(),
                        if (hideChrome && Platform.isMacOS && document != null)
                          _macEditingBar(),
                        Expanded(
                          child: JournalWorkspaceLayout(
                            editor: _writer(keyboardWriting: keyboardWriting),
                            sources: _sources(
                              compactLessonReading: compactLessonReading,
                            ),
                            showPhoneTabs: !compactLessonReading,
                            mode: hideChrome
                                ? JournalPaneMode.journalOnly
                                : paneMode,
                            focus: hideChrome,
                            phoneSources: hideChrome ? false : phoneSources,
                            fraction: fraction,
                            onPhoneSources: (value) =>
                                setState(() => phoneSources = value),
                            onFraction: (value) =>
                                setState(() => fraction = value),
                            onDragEnd: () => unawaited(_layout()),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JournalPassage extends StatefulWidget {
  const _JournalPassage({required this.reference});
  final String reference;
  @override
  State<_JournalPassage> createState() => _JournalPassageState();
}

class _JournalPassageState extends State<_JournalPassage> {
  late final verses = loadLibraryPopupVerses(widget.reference);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.reference, style: Theme.of(context).textTheme.titleMedium),
        FutureBuilder<List<LibraryPopupVerse>>(
          future: verses,
          builder: (context, snapshot) => snapshot.hasData
              ? SelectableText(
                  snapshot.data!
                      .map(
                        (v) =>
                            '${v.label} ${html_parser.parseFragment(v.html).text}',
                      )
                      .join('\n\n'),
                  style: const TextStyle(fontSize: 18, height: 1.6),
                )
              : Text(
                  snapshot.hasError
                      ? 'Open this reading in L to view the source.'
                      : 'Loading…',
                ),
        ),
      ],
    ),
  );
}

/// Remembers a saved Mac file in the open and save pickers' history.
Future<void> _rememberMacFile(Object? path) async {
  if (path is! String) return;
  try {
    await JournalFileLocations.rememberOpenedFile(path);
    await JournalFileLocations.rememberSavedFile(path);
  } catch (_) {
    // The saved file remains linked even if picker history cannot be saved.
  }
}

/// Whether the Journal opens a file of this name as a document; on iPhone
/// and iPad any other file is shown in a preview.
bool _journalOpens(String lowerName) => const [
  '.docx',
  '.html',
  '.htm',
  '.rtf',
  '.txt',
  '.journal',
  '.json',
].any(lowerName.endsWith);

/// Whether this device can print a Journal document.
bool get _journalPrints =>
    Platform.isMacOS || Platform.isIOS || Platform.isAndroid;
