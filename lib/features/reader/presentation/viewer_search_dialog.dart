import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_settings_service.dart';
import '../../../core/database/study_bible_database.dart';
import '../../../core/input/dictation_text_field.dart';
import '../../library/presentation/library_book_reader_screen.dart';
import '../../library/data/library_catalog_service.dart';
import '../../library/presentation/library_catalog_search_panel.dart';
import '../../library/presentation/elibrary_highlight_results.dart';
import '../../library/presentation/library_item_open_guard.dart';
import '../../library/presentation/library_font_scale.dart';
import '../data/highlight_groups_repository.dart';
import '../data/highlights_repository.dart';
import 'viewer_book_group_colors.dart';
import 'reader_search_mode_picker.dart';
import 'viewer_search_filter_widgets.dart';
import 'viewer_search_models.dart';
import 'viewer_search_options.dart';
import 'viewer_search_query.dart';
import 'viewer_search_results_panel.dart';
import 'tag_quick_apply_helper.dart';
import '../../search/search_highlight_helper.dart';
import '../../search/super_search_dialog.dart';

double _viewerSearchDialogWidthFor(double screenWidth) {
  if (screenWidth < 700) {
    return (screenWidth - 32).clamp(280.0, double.infinity);
  }
  return (screenWidth * 0.75).clamp(0.0, 1100.0);
}

Future<ViewerSearchSelection?> showViewerSearchDialog(
  BuildContext context, {
  required double fontScale,
  String? lastSearchTerm,
  String? currentTag,
  VoidCallback? onReturnToBible,
  Future<void> Function(String tag)? onBibleResultAdded,
  ReaderSearchMode initialMode = ReaderSearchMode.bible,
  int? initialHighlightGroupId,
  bool startInHighlightMode = false,
  bool embeddedInJournal = false,
}) {
  return showGeneralDialog<ViewerSearchSelection>(
    context: context,
    useRootNavigator: !embeddedInJournal,
    barrierDismissible: true,
    barrierLabel: 'Search',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (context, route, page) => SafeArea(
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: ViewerSearchDialog(
            fontScale: fontScale,
            lastSearchTerm: lastSearchTerm,
            currentTag: currentTag,
            onReturnToBible: onReturnToBible,
            onBibleResultAdded: onBibleResultAdded,
            initialMode: initialMode,
            initialHighlightGroupId: initialHighlightGroupId,
            startInHighlightMode: startInHighlightMode,
            embeddedInJournal: embeddedInJournal,
          ),
        ),
      ),
    ),
  );
}

class ViewerSearchDialog extends StatefulWidget {
  const ViewerSearchDialog({
    super.key,
    required this.fontScale,
    this.lastSearchTerm,
    this.currentTag,
    this.onReturnToBible,
    this.onBibleResultAdded,
    this.initialMode = ReaderSearchMode.bible,
    this.initialHighlightGroupId,
    this.startInHighlightMode = false,
    this.embeddedInJournal = false,
  });

  final double fontScale;
  final String? lastSearchTerm;
  final String? currentTag;
  final VoidCallback? onReturnToBible;
  final Future<void> Function(String tag)? onBibleResultAdded;
  final ReaderSearchMode initialMode;
  final int? initialHighlightGroupId;
  final bool startInHighlightMode;
  final bool embeddedInJournal;

  @override
  State<ViewerSearchDialog> createState() => _ViewerSearchDialogState();
}

class _ViewerSearchDialogState extends State<ViewerSearchDialog> {
  static const _pageSize = 200;
  final _tagRepository = HashTagRepository();
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  List<PassageSearchResult> _results = const [];
  List<BookRecord> _books = const [];
  List<HighlightGroupRecord> _highlightGroups = const [];
  var _selectedSection = 'All';
  int? _selectedBookNumber;
  int? _selectedHighlightGroupId;
  bool _lookupByHighlight = false;
  late ReaderSearchMode _mode;
  String? _activeSearchTerm;
  BibleSearchSessionSnapshot? _rememberedBibleSearchSession;
  int? _bibleSearchResultsScrollIndex;
  int? _bibleSearchResultsScrollToken;
  int _bibleSearchResultsScrollSequence = 0;
  String? _currentDefaultTag;
  bool _loadingCurrentDefaultTag = true;
  var _isLoading = false;
  int _searchRequest = 0;
  var _hasSearched = false;
  var _isBroadSearch = false;
  var _totalResultsCount = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onQueryChanged);
    _mode = widget.initialMode;
    _lookupByHighlight = widget.startInHighlightMode;
    _selectedHighlightGroupId = widget.initialHighlightGroupId;
    _loadBooks();
    _loadHighlightGroups();
    if ((widget.currentTag ?? '').trim().isNotEmpty) {
      _currentDefaultTag = widget.currentTag!.trim();
      _loadingCurrentDefaultTag = false;
    } else {
      _loadCurrentDefaultTag();
    }
    _loadRememberedBibleSearchSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_lookupByHighlight) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onQueryChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCurrentDefaultTag() async {
    final explicitCurrentTag = widget.currentTag?.trim() ?? '';
    if (explicitCurrentTag.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _currentDefaultTag = explicitCurrentTag;
        _loadingCurrentDefaultTag = false;
      });
      return;
    }
    final defaultTag = await _tagRepository.loadActiveDefaultTag();
    if (!mounted) return;
    setState(() {
      _currentDefaultTag = defaultTag;
      _loadingCurrentDefaultTag = false;
    });
  }

  Future<String?> _syncCurrentDefaultTag() async {
    final explicitCurrentTag = widget.currentTag?.trim() ?? '';
    if (explicitCurrentTag.isNotEmpty) {
      if (!mounted) return explicitCurrentTag;
      setState(() {
        _currentDefaultTag = explicitCurrentTag;
        _loadingCurrentDefaultTag = false;
      });
      return explicitCurrentTag;
    }
    final defaultTag = await _tagRepository.loadActiveDefaultTag();
    if (!mounted) return null;
    setState(() {
      _currentDefaultTag = defaultTag;
      _loadingCurrentDefaultTag = false;
    });
    return defaultTag;
  }

  Future<void> _loadRememberedBibleSearchSession() async {
    if (_mode != ReaderSearchMode.bible) return;
    final remembered = BibleSearchSessionSnapshot.fromJsonString(
      await AppSettingsService.instance.loadLastBibleSearchSessionJson(),
    );
    if (!mounted) return;
    if (remembered == null && (widget.lastSearchTerm ?? '').trim().isEmpty) {
      return;
    }
    setState(() {
      _rememberedBibleSearchSession = remembered;
    });
  }

  void _insertSearchToken(String token) {
    final selection = _controller.selection;
    final text = _controller.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final prefix = text.substring(0, start);
    final suffix = text.substring(end);
    final needsLeadingSpace =
        prefix.isNotEmpty && !prefix.endsWith(' ') && token != ')';
    final needsTrailingSpace =
        suffix.isNotEmpty && !suffix.startsWith(' ') && token != '(';
    final inserted =
        '${needsLeadingSpace ? ' ' : ''}$token${needsTrailingSpace ? ' ' : ''}';
    final nextText = '$prefix$inserted$suffix';
    final caretOffset = (prefix + inserted).length;

    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: caretOffset),
    );
    _focusNode.requestFocus();
  }

  void _setSearchMode(ReaderSearchMode mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
    });
    if (_mode == ReaderSearchMode.bible) {
      if (_lookupByHighlight) {
        if (!_hasSearched && !_isLoading) {
          unawaited(_performSearch(persistRememberedSession: false));
        }
        return;
      }
      if (_controller.text.trim().isEmpty) {
        unawaited(_loadRememberedBibleSearchSession());
      }
      _focusNode.requestFocus();
    }
  }

  Future<void> _loadBooks() async {
    final books = await StudyBibleDatabase.instance.loadBooks();
    if (!mounted) return;
    setState(() {
      _books = books;
    });
  }

  Future<void> _loadHighlightGroups() async {
    final groups = await HighlightGroupsRepository().loadGroups();
    if (!mounted) return;
    setState(() {
      _highlightGroups = groups;
      if (!groups.any((group) => group.id == _selectedHighlightGroupId)) {
        _selectedHighlightGroupId = groups.firstOrNull?.id;
      }
    });
    if (_lookupByHighlight && _mode == ReaderSearchMode.bible) {
      await _performSearch(persistRememberedSession: false);
    }
  }

  void _selectHighlightGroup(int? groupId) {
    if (groupId == null || groupId == _selectedHighlightGroupId) return;
    _searchRequest++;
    setState(() {
      _selectedHighlightGroupId = groupId;
      _results = const [];
      _hasSearched = false;
      _isLoading = false;
      _isBroadSearch = false;
      _totalResultsCount = 0;
    });
    if (_mode == ReaderSearchMode.bible) {
      unawaited(_performSearch(persistRememberedSession: false));
    }
  }

  Future<void> _performSearch({
    bool append = false,
    bool persistRememberedSession = true,
  }) async {
    final query = _controller.text.trim();
    if (!_lookupByHighlight && query.isEmpty) return;
    if (_lookupByHighlight && _selectedHighlightGroupId == null) return;

    final request = ++_searchRequest;
    setState(() {
      _isLoading = true;
      if (!append) {
        _hasSearched = true;
        _bibleSearchResultsScrollIndex = null;
        _bibleSearchResultsScrollToken = null;
      }
    });

    if (_mode == ReaderSearchMode.bible && !_lookupByHighlight) {
      _activeSearchTerm = query;
      await AppSettingsService.instance.saveLastBibleSearch(query);
    }

    final search = _lookupByHighlight
        ? await _performHighlightLookup(append: append)
        : await StudyBibleDatabase.instance.searchPassages(
            query,
            section: _selectedSection,
            bookNumber: _selectedBookNumber,
            limit: _pageSize,
            offset: append ? _results.length : 0,
          );
    if (!mounted || request != _searchRequest) return;
    final rememberedSnapshot = BibleSearchSessionSnapshot(
      query: query,
      section: _selectedSection,
      bookNumber: _selectedBookNumber,
      lookupByHighlight: _lookupByHighlight,
      highlightGroupId: _lookupByHighlight ? _selectedHighlightGroupId : null,
      totalResultCount: search.totalCount,
    );
    setState(() {
      _results = append
          ? <PassageSearchResult>[..._results, ...search.results]
          : search.results;
      _totalResultsCount = search.totalCount;
      _isBroadSearch = search.totalCount > 200;
      _isLoading = false;
      if (!widget.startInHighlightMode || persistRememberedSession) {
        _rememberedBibleSearchSession = rememberedSnapshot;
      }
    });
    if (persistRememberedSession) {
      unawaited(
        AppSettingsService.instance.saveLastBibleSearchSessionJson(
          rememberedSnapshot.toJsonString(),
        ),
      );
    }
  }

  void _stepBibleResult(int offset) {
    final current = _bibleSearchResultsScrollIndex ?? 0;
    final next = current + offset;
    if (next < 0 || next >= _results.length) return;
    setState(() {
      _bibleSearchResultsScrollIndex = next;
      _bibleSearchResultsScrollToken = ++_bibleSearchResultsScrollSequence;
    });
  }

  Future<void> _showMissingTagDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choose a #tag'),
        content: const Text(
          'No valid current #tag is selected. Open the Tags screen and set a default #tag before using quick apply.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  ({String verseRef, int groupId, String stamp})? _trashedBibleHighlight;

  Future<void> _manageBibleHighlight(
    PassageSearchResult result, {
    required bool trash,
  }) async {
    final groupId = _selectedHighlightGroupId;
    if (groupId == null) return;
    final verseRef = '${result.bookName} ${result.chapter}:${result.verse}';
    final repository = HighlightsRepository();
    if (trash) {
      final stamp = DateTime.now().toUtc().toIso8601String();
      final count = await repository.setReviewHighlightsTrash(
        verseRef: verseRef,
        groupId: groupId,
        stamp: stamp,
      );
      if (!mounted || count == 0) return;
      setState(
        () => _trashedBibleHighlight = (
          verseRef: verseRef,
          groupId: groupId,
          stamp: stamp,
        ),
      );
    } else {
      final destination = await showDialog<HighlightGroupRecord>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Move highlight to group'),
          children: [
            for (final group in _highlightGroups)
              if (group.id != groupId)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(group),
                  child: Text(group.name),
                ),
          ],
        ),
      );
      if (!mounted || destination == null) return;
      await repository.moveReviewHighlights(
        verseRef: verseRef,
        fromGroup: groupId,
        toGroup: destination.id,
      );
    }
    if (mounted) await _performSearch();
  }

  Future<void> _undoBibleHighlightTrash() async {
    final trash = _trashedBibleHighlight;
    if (trash == null) return;
    setState(() => _trashedBibleHighlight = null);
    await HighlightsRepository().setReviewHighlightsTrash(
      verseRef: trash.verseRef,
      groupId: trash.groupId,
      stamp: trash.stamp,
      restore: true,
    );
    if (mounted) await _performSearch();
  }

  Future<PassageSearchResponse> _performHighlightLookup({
    required bool append,
  }) async {
    final groupId = _selectedHighlightGroupId;
    if (groupId == null) {
      return const PassageSearchResponse(results: [], totalCount: 0);
    }
    final refs = await HighlightGroupsRepository().loadVerseRefsForGroup(
      groupId,
    );
    return StudyBibleDatabase.instance.loadPassagesForVerseRefs(
      refs,
      section: _selectedSection,
      bookNumber: _selectedBookNumber,
      limit: _pageSize,
      offset: append ? _results.length : 0,
    );
  }

  Future<void> _openLibraryItem(
    LibraryCatalogSearchResult result,
    int index,
    List<LibraryCatalogSearchResult> results,
    String searchQuery,
    String collectionFilter,
  ) async {
    if (!await ensureLibraryItemOpenable(context, result.item)) return;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    final session = LibraryCatalogSearchSession(
      query: searchQuery,
      collectionFilter: collectionFilter == 'all' ? null : collectionFilter,
      results: List<LibraryCatalogSearchResult>.unmodifiable(results),
      currentIndex: index,
    );
    final target = result.targetForQuery(searchQuery);
    debugPrint(
      'search_result_open_requested '
      '${target?.diagnosticSummary ?? "work=${result.item.id} target=(none)"}',
    );
    unawaited(
      Future<void>.microtask(() {
        if (!navigator.mounted) return;
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => LibraryBookReaderScreen(
              item: result.item,
              searchTarget: target,
              searchQuery: searchQuery,
              highlightTerms: extractLibrarySearchHighlightTerms(searchQuery),
              searchSession: session,
              onReturnToBible: widget.onReturnToBible,
              embeddedInJournal: widget.embeddedInJournal,
            ),
          ),
        );
      }),
    );
  }

  String _searchResultMessage(
    String tag,
    HashTagSearchQuickApplyResult result,
  ) {
    if (result.inserted > 0) {
      if (result.createdDefaultTag) {
        return 'Created SearchResults and added result';
      }
      return 'Added to $tag';
    }
    if (result.skipped > 0) {
      return 'Already in $tag';
    }
    return 'Could not add to $tag';
  }

  Future<void> _quickApplyBibleSearchResult(PassageSearchResult result) async {
    try {
      final currentTag = (await _syncCurrentDefaultTag())?.trim() ?? '';
      if (currentTag.isEmpty) {
        await _showMissingTagDialog();
        return;
      }
      final repository = HashTagRepository();
      final defaultCategory = widget.currentTag?.trim().isNotEmpty == true
          ? await repository.loadTagCategory(currentTag)
          : await repository.loadDefaultTagCategory();
      final response = await repository.addBibleSearchResultToTag(
        tag: currentTag,
        result: result,
        category: defaultCategory,
      );
      if (!mounted || response.tag == null) return;
      if (response.inserted > 0) {
        final onBibleResultAdded = widget.onBibleResultAdded;
        if (onBibleResultAdded != null) {
          await onBibleResultAdded(response.tag!.trim());
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_searchResultMessage(response.tag!, response))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not add to #tag: $error')));
    }
  }

  String _sectionLabelForValue(String section) {
    final normalized = section.trim();
    if (normalized.isEmpty) {
      return '';
    }
    if (normalized == 'All') {
      return 'All';
    }
    for (final option in viewerSearchSectionOptions) {
      if (option.value == normalized) {
        return _abbreviatedSectionLabel(option.label);
      }
    }
    return _abbreviatedSectionLabel(normalized);
  }

  String _abbreviatedSectionLabel(String label) {
    switch (label.trim()) {
      case 'Old Testament':
        return 'OT';
      case 'New Testament':
        return 'NT';
      default:
        return label.trim();
    }
  }

  String _bookLabelForNumber(int? bookNumber) {
    if (bookNumber == null) return '';
    for (final book in _books) {
      if (book.bookNumber == bookNumber) {
        return book.bookName;
      }
    }
    return 'Book $bookNumber';
  }

  String _highlightGroupLabelForId(int? groupId) {
    if (groupId == null) return '';
    for (final group in _highlightGroups) {
      if (group.id == groupId) {
        return group.name.trim();
      }
    }
    return 'Highlight';
  }

  String _buildBibleRememberedSearchLabel() {
    final session = _rememberedBibleSearchSession;
    final query = session?.query.trim().isNotEmpty == true
        ? session!.query.trim()
        : (widget.lastSearchTerm ?? '').trim();
    if (query.isEmpty && session == null) {
      return '';
    }

    final parts = <String>[];
    if (query.isNotEmpty) {
      parts.add(stripWrappingSearchQuotes(query));
    }

    if (session != null) {
      final bookLabel = _bookLabelForNumber(session.bookNumber);
      final filterLabel = session.lookupByHighlight
          ? _highlightGroupLabelForId(session.highlightGroupId)
          : bookLabel.isNotEmpty
          ? bookLabel
          : _sectionLabelForValue(session.section);
      if (filterLabel.isNotEmpty) {
        parts.add(filterLabel);
      }
      if (session.hasCurrentIndex) {
        parts.add(session.counterLabel);
      } else if (session.totalResultCount > 0) {
        parts.add('${session.totalResultCount} results');
      }
    }

    return parts.isEmpty ? '' : 'Last search: ${parts.join(' — ')}';
  }

  Future<void> _resumeBibleRememberedSearch() async {
    final session = _rememberedBibleSearchSession;
    final query = session?.query.trim().isNotEmpty == true
        ? session!.query.trim()
        : (widget.lastSearchTerm ?? '').trim();
    if (query.isEmpty && session == null) {
      return;
    }

    if (!mounted) return;
    setState(() {
      if (session != null) {
        _selectedSection = session.section;
        _selectedBookNumber = session.bookNumber;
        _lookupByHighlight = session.lookupByHighlight;
        _selectedHighlightGroupId = session.highlightGroupId;
      }
      _controller.text = query;
      _controller.selection = TextSelection.collapsed(offset: query.length);
      _results = const [];
      _isBroadSearch = false;
      _totalResultsCount = 0;
      _hasSearched = false;
    });

    await _performSearch(persistRememberedSession: false);
    if (!mounted) return;

    if (session?.hasCurrentIndex == true) {
      while (_results.length <= session!.currentIndex! &&
          _results.length < _totalResultsCount) {
        await _performSearch(append: true, persistRememberedSession: false);
        if (!mounted) return;
      }
      if (_results.isNotEmpty) {
        final clampedIndex = session.currentIndex!
            .clamp(0, _results.length - 1)
            .toInt();
        final restoredSnapshot = BibleSearchSessionSnapshot(
          query: query,
          section: _selectedSection,
          bookNumber: _selectedBookNumber,
          lookupByHighlight: _lookupByHighlight,
          highlightGroupId: _lookupByHighlight
              ? _selectedHighlightGroupId
              : null,
          currentIndex: clampedIndex,
          totalResultCount: _totalResultsCount,
        );
        setState(() {
          _rememberedBibleSearchSession = restoredSnapshot;
          _bibleSearchResultsScrollIndex = clampedIndex;
          _bibleSearchResultsScrollToken = ++_bibleSearchResultsScrollSequence;
        });
        await AppSettingsService.instance.saveLastBibleSearchSessionJson(
          restoredSnapshot.toJsonString(),
        );
      }
    }
  }

  String _librarySearchStableRef(LibraryCatalogSearchResult result) {
    final target = result.target;
    if (target != null) {
      return target.stableSourceReference?.trim().isNotEmpty == true
          ? target.stableSourceReference!.trim()
          : 'elibrary:${target.libraryItemId}:block:${target.textBlockId}';
    }
    final item = result.item;
    final spine = item.spineIndex?.toString() ?? '';
    final paragraph = item.paragraphIndex?.toString() ?? '';
    final anchor = item.anchorId?.trim() ?? '';
    final href = item.epubHref?.trim() ?? '';
    return [
      'elibrary',
      item.id.trim(),
      spine,
      paragraph,
      anchor,
      href,
    ].join(':');
  }

  Future<void> _quickApplyLibrarySearchResult(
    LibraryCatalogSearchResult result,
    String searchQuery,
  ) async {
    try {
      final currentTag = (await _syncCurrentDefaultTag())?.trim() ?? '';
      if (currentTag.isEmpty) {
        await _showMissingTagDialog();
        return;
      }
      final paragraphText =
          (await LibraryCatalogService.instance.loadSearchResultParagraph(
            result,
          ))?.trim() ??
          '';
      if (paragraphText.isEmpty) {
        throw StateError('Missing paragraph text.');
      }
      final repository = HashTagRepository();
      final response = await repository.quickApplyELibrarySearchResult(
        bookTitle: result.item.displayTitle,
        locationText: result.locationText,
        paragraphText: paragraphText,
        stableRef: _librarySearchStableRef(result),
        referenceText: result.referenceText,
        sourceHref: result.item.epubHref,
        sourceAnchorId: result.item.anchorId,
        sourceSpineIndex: result.item.spineIndex,
        sourceParagraphIndex: result.item.paragraphIndex,
        sourceRelativePath: result.item.relativePath,
        searchQuery: searchQuery,
        tag: currentTag,
      );
      if (!mounted || response.tag == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_searchResultMessage(response.tag!, response))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not add to #tag: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dialogScale = widget.fontScale.clamp(1.0, 2.4);
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: ((theme.textTheme.bodyMedium?.fontSize ?? 14) * dialogScale)
          .clamp(14.0, 22.0),
    );
    final bookOptions = buildViewerSearchBookOptions(_books, _selectedSection);
    final selectedBook = bookOptions.firstWhere(
      (option) => option.bookNumber == _selectedBookNumber,
      orElse: () => bookOptions.first,
    );
    final selectedHighlightGroup = _highlightGroups
        .cast<HighlightGroupRecord?>()
        .firstWhere(
          (group) => group?.id == _selectedHighlightGroupId,
          orElse: () =>
              _highlightGroups.isEmpty ? null : _highlightGroups.first,
        );
    final isBibleMode = _mode == ReaderSearchMode.bible;
    final bibleSearchTerm = _activeSearchTerm ?? _controller.text.trim();
    final rememberedBibleSearchLabel = _buildBibleRememberedSearchLabel();
    final highlightTerms = isBibleMode && !_lookupByHighlight
        ? extractViewerSearchHighlightTerms(bibleSearchTerm)
        : const <String>[];

    final screenSize = MediaQuery.sizeOf(context);
    final dialogWidth = _viewerSearchDialogWidthFor(screenSize.width);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: theme.colorScheme.surface,
      child: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: dialogWidth,
            maxWidth: dialogWidth,
            maxHeight: screenSize.height * 0.85,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 340;
              final isRoomy = constraints.maxWidth >= 430;
              final fieldSpacing = isCompact ? 6.0 : (isRoomy ? 12.0 : 8.0);
              final horizontalPadding = isCompact
                  ? 12.0
                  : (isRoomy ? 18.0 : 16.0);
              final topFieldPadding = isCompact
                  ? 12.0
                  : (isRoomy ? 18.0 : 14.0);
              final resultTopPadding = isCompact
                  ? 6.0
                  : (isRoomy ? 14.0 : 10.0);
              final resultsPanelHeight = (constraints.maxHeight * 0.42)
                  .clamp(220.0, 360.0)
                  .toDouble();
              final syntaxText = isCompact
                  ? '*, (), "", AND/OR/NOT'
                  : 'Supports *, (), "phrases", AND, OR, NOT';
              final actionSpacing = isCompact ? 6.0 : 8.0;

              final bibleBody = SingleChildScrollView(
                padding: EdgeInsets.only(
                  bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  children: [
                    if (!_lookupByHighlight)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          topFieldPadding,
                          horizontalPadding,
                          fieldSpacing,
                        ),
                        child: DictationTextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          active: isBibleMode,
                          dictationLabel: 'Dictate Bible search',
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _performSearch(),
                          decoration: InputDecoration(
                            labelText: isCompact
                                ? 'Search phrase'
                                : 'Search for a phrase (e.g., "in the beginning")',
                            hintText: 'Use * as a wildcard',
                            border: const OutlineInputBorder(),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_controller.text.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Clear Bible search',
                                    icon: const Icon(Icons.clear),
                                    onPressed: () {
                                      _controller.clear();
                                      setState(() {
                                        _results = const [];
                                        _hasSearched = false;
                                        _isBroadSearch = false;
                                        _totalResultsCount = 0;
                                        _activeSearchTerm = null;
                                      });
                                    },
                                  ),
                                IconButton(
                                  tooltip: 'Search Bible',
                                  icon: const Icon(Icons.search),
                                  onPressed: _performSearch,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                      ),
                      child: isCompact
                          ? Column(
                              children: [
                                ViewerSearchSectionFilterField(
                                  selectedSection: _selectedSection,
                                  sectionOptions: viewerSearchSectionOptions,
                                  sectionColor: _sectionColor,
                                  compact: true,
                                  onChanged: (value) {
                                    if (value == _selectedSection) return;
                                    setState(() {
                                      _selectedSection = value;
                                      _selectedBookNumber = null;
                                      _results = const [];
                                    });
                                    if (_hasSearched && !_isLoading) {
                                      _performSearch();
                                    }
                                  },
                                ),
                                SizedBox(height: fieldSpacing),
                                ViewerSearchBookFilterField(
                                  selectedBookLabel: selectedBook.label,
                                  selectedBookNumber: _selectedBookNumber,
                                  bookOptions: bookOptions,
                                  compact: true,
                                  onChanged: (bookNumber) {
                                    if (bookNumber == _selectedBookNumber) {
                                      return;
                                    }
                                    setState(() {
                                      _selectedBookNumber = bookNumber;
                                      _results = const [];
                                    });
                                    if (_hasSearched && !_isLoading) {
                                      _performSearch();
                                    }
                                  },
                                ),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: ViewerSearchSectionFilterField(
                                    selectedSection: _selectedSection,
                                    sectionOptions: viewerSearchSectionOptions,
                                    sectionColor: _sectionColor,
                                    compact: false,
                                    onChanged: (value) {
                                      if (value == _selectedSection) return;
                                      setState(() {
                                        _selectedSection = value;
                                        _selectedBookNumber = null;
                                        _results = const [];
                                      });
                                      if (_hasSearched && !_isLoading) {
                                        _performSearch();
                                      }
                                    },
                                  ),
                                ),
                                SizedBox(width: fieldSpacing),
                                Expanded(
                                  child: ViewerSearchBookFilterField(
                                    selectedBookLabel: selectedBook.label,
                                    selectedBookNumber: _selectedBookNumber,
                                    bookOptions: bookOptions,
                                    compact: false,
                                    onChanged: (bookNumber) {
                                      if (bookNumber == _selectedBookNumber) {
                                        return;
                                      }
                                      setState(() {
                                        _selectedBookNumber = bookNumber;
                                        _results = const [];
                                      });
                                      if (_hasSearched && !_isLoading) {
                                        _performSearch();
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                    ),
                    if (rememberedBibleSearchLabel.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          fieldSpacing,
                          horizontalPadding,
                          0,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 44),
                              foregroundColor: theme.colorScheme.onSurface,
                              textStyle: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w600,
                                fontSize:
                                    ((theme.textTheme.bodyMedium?.fontSize ??
                                                14) *
                                            dialogScale)
                                        .clamp(14.0, 20.0),
                                height: 1.15,
                              ),
                            ),
                            onPressed: _resumeBibleRememberedSearch,
                            child: Text.rich(
                              TextSpan(
                                text: rememberedBibleSearchLabel,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                  fontSize:
                                      ((theme.textTheme.bodyMedium?.fontSize ??
                                                  14) *
                                              dialogScale)
                                          .clamp(14.0, 20.0),
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_lookupByHighlight) ...[
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          fieldSpacing,
                          horizontalPadding,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              syntaxText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            SizedBox(height: isCompact ? 4 : 6),
                            Wrap(
                              spacing: actionSpacing,
                              runSpacing: actionSpacing,
                              children: [
                                ViewerSearchActionChip(
                                  label: 'AND',
                                  onTap: () => _insertSearchToken('AND'),
                                ),
                                ViewerSearchActionChip(
                                  label: 'OR',
                                  onTap: () => _insertSearchToken('OR'),
                                ),
                                ViewerSearchActionChip(
                                  label: 'NOT',
                                  onTap: () => _insertSearchToken('NOT'),
                                ),
                                ViewerSearchActionChip(
                                  label: '(',
                                  onTap: () => _insertSearchToken('('),
                                ),
                                ViewerSearchActionChip(
                                  label: ')',
                                  onTap: () => _insertSearchToken(')'),
                                ),
                                ViewerSearchActionChip(
                                  label: 'Reset',
                                  onTap: () {
                                    _controller.clear();
                                    setState(() {
                                      _results = const [];
                                      _hasSearched = false;
                                      _isBroadSearch = false;
                                      _totalResultsCount = 0;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_isBroadSearch)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          resultTopPadding,
                          horizontalPadding,
                          0,
                        ),
                        child: Text(
                          'Showing ${_results.length} of $_totalResultsCount matches',
                          style: bodyStyle,
                        ),
                      ),
                    if (_results.length > 1 && !_isLoading)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Previous Bible search hit',
                            onPressed: (_bibleSearchResultsScrollIndex ?? 0) > 0
                                ? () => _stepBibleResult(-1)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text(
                            '${(_bibleSearchResultsScrollIndex ?? 0) + 1} / $_totalResultsCount',
                            style: bodyStyle,
                          ),
                          IconButton(
                            tooltip: 'Next Bible search hit',
                            onPressed:
                                (_bibleSearchResultsScrollIndex ?? 0) <
                                    _results.length - 1
                                ? () => _stepBibleResult(1)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    if (_lookupByHighlight && _trashedBibleHighlight != null)
                      TextButton(
                        onPressed: _undoBibleHighlightTrash,
                        child: const Text('Undo highlight trash'),
                      ),
                    ViewerSearchResultsPanel(
                      results: _results,
                      isLoading: _isLoading,
                      hasSearched: _hasSearched,
                      totalResultsCount: _totalResultsCount,
                      titleStyle: titleStyle,
                      bodyStyle: bodyStyle,
                      maxHeight: resultsPanelHeight,
                      highlightTerms: highlightTerms,
                      currentTag: _currentDefaultTag,
                      isCurrentTagLoading: _loadingCurrentDefaultTag,
                      selectedIndex: _bibleSearchResultsScrollIndex,
                      scrollToIndex: _bibleSearchResultsScrollIndex,
                      scrollRequestToken: _bibleSearchResultsScrollToken,
                      onLoadMore: () => _performSearch(append: true),
                      onSelectResult: (result, index) {
                        final session = BibleSearchSession(
                          query: bibleSearchTerm,
                          section: _selectedSection,
                          bookNumber: _selectedBookNumber,
                          lookupByHighlight: _lookupByHighlight,
                          highlightGroupId: _lookupByHighlight
                              ? _selectedHighlightGroupId
                              : null,
                          results: List<PassageSearchResult>.unmodifiable(
                            _results,
                          ),
                          currentIndex: index,
                          totalResultCount: _totalResultsCount,
                        );
                        unawaited(
                          AppSettingsService.instance
                              .saveLastBibleSearchSessionJson(
                                BibleSearchSessionSnapshot.fromSession(
                                  session,
                                ).toJsonString(),
                              ),
                        );
                        Navigator.of(context).pop(
                          ViewerSearchSelection(
                            blockId: result.blockId,
                            bookNumber: result.bookNumber,
                            chapter: result.chapter,
                            verse: result.verse,
                            lastSearchTerm: bibleSearchTerm,
                            bibleSearchSession: session,
                          ),
                        );
                      },
                      onQuickApplyResult: _lookupByHighlight
                          ? null
                          : _quickApplyBibleSearchResult,
                      resultActions: !_lookupByHighlight
                          ? null
                          : (result) => Wrap(
                              spacing: 8,
                              children: [
                                IconButton(
                                  onPressed: _highlightGroups.length < 2
                                      ? null
                                      : () => _manageBibleHighlight(
                                          result,
                                          trash: false,
                                        ),
                                  tooltip: 'Move to Group',
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  onPressed: () => _manageBibleHighlight(
                                    result,
                                    trash: true,
                                  ),
                                  tooltip: 'Move to Trash',
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              );

              final libraryBody = _lookupByHighlight
                  ? switch (selectedHighlightGroup) {
                      final group? when !isBibleMode =>
                        ElibraryHighlightResults(
                          key: ValueKey(group.id),
                          group: group,
                          groups: _highlightGroups,
                        ),
                      _ => const SizedBox.shrink(),
                    }
                  : LibraryFontScaleScope(
                      scale: widget.fontScale,
                      child: LibraryCatalogSearchPanel(
                        active: !isBibleMode,
                        onSelectItem: _openLibraryItem,
                        onQuickApplyItem: _quickApplyLibrarySearchResult,
                      ),
                    );

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: 'Close Search',
                        ),
                        Expanded(
                          child: Center(
                            child: Text('Search', style: titleStyle),
                          ),
                        ),
                        if (_lookupByHighlight)
                          const SizedBox(width: 48)
                        else
                          TextButton(
                            onPressed: () => showSuperSearchDialog(
                              context,
                              initialQuery: _controller.text,
                              embeddedInJournal: widget.embeddedInJournal,
                            ),
                            child: const Text('Super Search'),
                          ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: theme.dividerColor),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      topFieldPadding,
                      horizontalPadding,
                      fieldSpacing,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choose whether to search the Bible or the eLibrary.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        SizedBox(height: isCompact ? 8 : 10),
                        SegmentedButton<ReaderSearchMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment<ReaderSearchMode>(
                              value: ReaderSearchMode.bible,
                              icon: Icon(Icons.menu_book_outlined, size: 18),
                              label: Text('Bible'),
                            ),
                            ButtonSegment<ReaderSearchMode>(
                              value: ReaderSearchMode.elibrary,
                              icon: Icon(
                                Icons.library_books_outlined,
                                size: 18,
                              ),
                              label: Text('eLibrary'),
                            ),
                          ],
                          selected: {_mode},
                          onSelectionChanged: (selection) {
                            if (selection.isEmpty) return;
                            _setSearchMode(selection.first);
                          },
                        ),
                      ],
                    ),
                  ),
                  if (_lookupByHighlight)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        topFieldPadding,
                        horizontalPadding,
                        fieldSpacing,
                      ),
                      child: ViewerSearchHighlightFilterField(
                        selectedGroup: selectedHighlightGroup,
                        groups: _highlightGroups,
                        compact: true,
                        onChanged: _selectHighlightGroup,
                      ),
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: isBibleMode ? 0 : 1,
                      children: [bibleBody, libraryBody],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Color? _sectionColor(ViewerSearchSectionOption section) {
    if (section.bookNumber != null) {
      return viewerBookGroupColor(section.bookNumber!);
    }
    return section.color;
  }
}
