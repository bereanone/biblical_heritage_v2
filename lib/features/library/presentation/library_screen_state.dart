part of 'library_screen.dart';

class _LibraryScreenState extends State<LibraryScreen> with RouteAware {
  static const Set<String> _supportedCollectionFilterValues = <String>{
    'egw_books',
    'egw_devotionals',
    'egw_commentaries',
    'egw_misc_collections',
    'egw_pamphlets',
    'egw_periodicals',
    'egw_manuscript_releases',
    'adventist_pioneer_library',
  };

  static const _coverSizeSetting = 'elibrary_shelf_cover_size';

  final _service = LibraryCatalogService.instance;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  // The keyboard-open layout moves the search field into a scrolling form.
  // A stable GlobalKey lets Flutter relocate
  // its Element (and the EditableText's live input connection) across those
  // positions instead of disposing and recreating it, which would otherwise
  // close the on-screen keyboard mid-focus.
  final GlobalKey _searchFieldKey = GlobalKey();
  LibraryRootSelection? _selection;
  bool _loading = true;
  String _loadingStatus = 'Loading library...';
  String? _loadingError;
  _LibraryTab _tab = _LibraryTab.topShelf;
  List<String> _topShelfIds = [];
  _LibraryView _view = _LibraryView.shelf;
  _LibraryCoverSize _coverSize = _LibraryCoverSize.medium;
  double _viewerFontScale = 1.3;
  String _fileTypeFilter = libraryMediaFilterAll;
  String _collectionFilter = 'all';
  String _searchQuery = '';
  bool _showSourceSearch = false;
  String? _selectedInitialLetter;
  String? _selectedBookId;
  bool _openingBook = false;
  List<LibraryCatalogItem> _items = const [];
  PioneerCapturedHtmlAvailableImportReport? _captureImportReport;
  bool _loadingCaptureImports = false;
  bool _captureImportDialogVisible = false;
  PageRoute<dynamic>? _observedRoute;
  final _downloadJob = ELibrarySetupJob.instance;
  final _topShelfDownloads = TopShelfDownloads.instance;
  late int _observedDownloadCompletion;
  late int _observedTopShelfCount;

  @override
  void initState() {
    super.initState();
    _observedDownloadCompletion = _downloadJob.completionCount;
    _downloadJob.addListener(_onDownloadChanged);
    _observedTopShelfCount = _topShelfDownloads.installedCount;
    _topShelfDownloads.addListener(_onTopShelfDownloadChanged);
    final initialReport = widget.initialCapturedImportReport;
    if (initialReport != null) {
      _captureImportReport = initialReport;
      _loading = false;
      _loadingStatus = 'Library loaded.';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !initialReport.hasAvailableImports) {
          return;
        }
        unawaited(_showCaptureImportOffer(initialReport));
      });
      return;
    }
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _observedRoute) {
      if (_observedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _observedRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    _downloadJob.removeListener(_onDownloadChanged);
    _topShelfDownloads.removeListener(_onTopShelfDownloadChanged);
    appRouteObserver.unsubscribe(this);
    _observedRoute = null;
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onDownloadChanged() {
    if (_observedDownloadCompletion == _downloadJob.completionCount) return;
    _observedDownloadCompletion = _downloadJob.completionCount;
    if (_downloadJob.catalogChanged) unawaited(_reloadItems());
  }

  void _onTopShelfDownloadChanged() {
    final count = _topShelfDownloads.installedCount;
    if (count == _observedTopShelfCount) return;
    _observedTopShelfCount = count;
    unawaited(_reloadItems());
  }

  void _watchLibraryVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (_observedRoute?.isCurrent ?? false)) {
        unawaited(WatchLibraryCatalog.visibleReader('library'));
      }
    });
  }

  @override
  void didPush() => _watchLibraryVisible();

  @override
  void didPopNext() {
    _watchLibraryVisible();
    unawaited(_reloadItems());
  }

  Future<void> _load() async {
    final startedAt = DateTime.now();
    if (mounted) {
      setState(() {
        _loading = true;
        _loadingStatus = 'Loading library...';
        _loadingError = null;
      });
      unawaited(WatchLibraryCatalog.refresh());
    }
    try {
      final selectionFuture = LibraryRootService.instance.loadSelection();
      final viewerFontScaleFuture = AppSettingsService.instance
          .loadViewerFontScale();
      final fileTypeFilterFuture = AppSettingsService.instance
          .loadElibraryMediaFilter();
      final collectionFilterFuture = AppSettingsService.instance
          .loadElibraryCollectionFilter();
      final coverSizeFuture = AppSettingsService.instance.loadRawSetting(
        _coverSizeSetting,
      );
      final itemsFuture = _service.loadItems(hydrateMetadata: false);
      await selectionFuture;
      final viewerFontScale = await viewerFontScaleFuture;
      final fileTypeFilter = normalizeLibraryMediaFilter(
        await fileTypeFilterFuture,
      );
      final coverSize = _LibraryCoverSize.fromSetting(await coverSizeFuture);
      final storedCollectionFilter = await collectionFilterFuture;
      final collectionFilter = storedCollectionFilter == null
          ? _collectionFilter
          : _normalizeCollectionFilterSelection(storedCollectionFilter);
      final items = await itemsFuture;
      final selection = await LibraryRootService.instance.loadSelection();
      final topShelfRaw = await _savedShelfFor(items);
      final topShelf = await _preferAcceptedPpShelf(
        _decodeShelfIds(topShelfRaw),
        items,
      );

      if (!mounted) return;
      setState(() {
        _selection = selection;
        _items = items;
        _topShelfIds = topShelf;
        // New users should see the included books before curating a shelf.
        if (topShelfRaw == null &&
            topShelf.isEmpty &&
            _tab == _LibraryTab.topShelf) {
          _tab = _LibraryTab.books;
        }
        _viewerFontScale = viewerFontScale;
        _coverSize = coverSize;
        _fileTypeFilter = fileTypeFilter;
        _collectionFilter = collectionFilter;
        _loading = false;
        _loadingStatus = 'Library loaded.';
        _loadingError = null;
      });
      debugPrint(
        'eLibrary indexed view usable in '
        '${DateTime.now().difference(startedAt).inMilliseconds}ms '
        '(${items.length} items).',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _syncSelectionAndNavigation(
            _filteredBooks,
            preferExistingSelection: false,
          ),
        );
        unawaited(_refreshCaptureImportReport(promptOnDiscovery: true));
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingStatus = 'Library could not finish loading.';
        _loadingError = error.toString();
      });
    }
  }

  Future<void> _reloadItems() async {
    final items = await _service.loadItems(hydrateMetadata: false);
    final topShelfRaw = await _savedShelfFor(items);
    final topShelf = await _preferAcceptedPpShelf(
      _decodeShelfIds(topShelfRaw),
      items,
    );
    final coverSize = _LibraryCoverSize.fromSetting(
      await AppSettingsService.instance.loadRawSetting(_coverSizeSetting),
    );
    if (!mounted) return;
    setState(() {
      _items = items;
      _topShelfIds = topShelf;
      _coverSize = coverSize;
    });
    unawaited(WatchLibraryCatalog.refresh());
    await _refreshCaptureImportReport(promptOnDiscovery: false);
    await _syncSelectionAndNavigation(
      _filteredBooks,
      preferExistingSelection: true,
    );
  }

  Future<void> _refreshCaptureImportReport({
    required bool promptOnDiscovery,
  }) async {
    if (shouldSkipCaptureClipperStartupScan()) {
      if (mounted) setState(() => _loadingCaptureImports = false);
      debugPrint(
        'CaptureClipper library availability scan skipped by development override.',
      );
      return;
    }
    // Startup already performs this folder discovery. Repeating it as soon
    // as eLibrary paints can monopolize the UI isolate and, when a candidate
    // exists, introduce a modal barrier that makes the apparently loaded
    // screen dim and unresponsive. Adopt the startup snapshot here; explicit
    // refresh/import actions below still request a fresh scan.
    if (promptOnDiscovery && widget.capturedImportAvailabilityLoader == null) {
      final cached =
          PioneerCapturedHtmlImportAvailabilityService.instance.latestReport;
      if (!mounted) return;
      setState(() {
        _captureImportReport = cached;
        _loadingCaptureImports = false;
      });
      return;
    }
    if (mounted) {
      setState(() => _loadingCaptureImports = true);
    }
    try {
      final report =
          await (widget.capturedImportAvailabilityLoader ??
              _defaultCapturedImportAvailabilityLoader)();
      if (!mounted) return;
      setState(() {
        _captureImportReport = report;
        _loadingCaptureImports = false;
      });
      if (promptOnDiscovery && report.hasAvailableImports) {
        await _showCaptureImportOffer(report);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingCaptureImports = false;
      });
      debugPrint('CaptureClipper import discovery failed: $error');
    }
  }

  void _openCaptureImports() {
    unawaited(_handleOpenCaptureImports());
  }

  Future<void> _handleOpenCaptureImports() async {
    final report = _captureImportReport;
    if (report == null || !report.hasAvailableImports) {
      await _refreshCaptureImportReport(promptOnDiscovery: false);
    }
    if (!mounted) return;
    final refreshedReport = _captureImportReport;
    if (refreshedReport == null || !refreshedReport.hasAvailableImports) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No CaptureClipper imports are currently available.'),
        ),
      );
      return;
    }
    await _showCaptureImportOffer(refreshedReport);
  }

  Future<void> _showCaptureImportOffer(
    PioneerCapturedHtmlAvailableImportReport report,
  ) async {
    if (_captureImportDialogVisible ||
        !mounted ||
        !report.hasAvailableImports) {
      return;
    }
    final availableImports = report.imports;
    _captureImportDialogVisible = true;
    List<String>? selectedPaths;
    try {
      selectedPaths = await showDialog<List<String>?>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          final selected = <String>{
            for (final candidate in availableImports) candidate.folderPath,
          };
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final title = availableImports.length == 1
                  ? '1 CaptureClipper book is ready to import'
                  : '${availableImports.length} CaptureClipper books are ready to import';
              final subtitle = availableImports.length == 1
                  ? '${availableImports.first.folderName}. Import now?'
                  : 'Select one or more books to import.';
              return AlertDialog(
                title: Text(title),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(subtitle),
                        const SizedBox(height: 12),
                        if (availableImports.length > 1)
                          ...availableImports.map(
                            (candidate) => CheckboxListTile(
                              value: selected.contains(candidate.folderPath),
                              onChanged: (checked) {
                                setDialogState(() {
                                  if (checked == true) {
                                    selected.add(candidate.folderPath);
                                  } else {
                                    selected.remove(candidate.folderPath);
                                  }
                                });
                              },
                              title: Text(candidate.displayLabel),
                              subtitle: Text(candidate.author),
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                            ),
                          )
                        else
                          Text(
                            availableImports.single.displayLabel,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        const SizedBox(height: 8),
                        const Text(
                          'You can import later from the Capture Imports button.',
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Not Now'),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.of(
                            dialogContext,
                          ).pop(selected.toList(growable: false)),
                    child: const Text('Import'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() => _captureImportDialogVisible = false);
      } else {
        _captureImportDialogVisible = false;
      }
    }
    if (selectedPaths == null || selectedPaths.isEmpty || !mounted) {
      return;
    }
    try {
      final report = await PioneerCapturedHtmlImportFolderService.instance
          .importConfiguredCloudFolder(selectedFolderPaths: selectedPaths);
      if (!mounted) return;
      final importedCount = report.importedCount + report.repairedCount;
      final skippedCount = report.skippedCount;
      PioneerCapturedHtmlCloudFolderImportEntry? failedEntry;
      PioneerCapturedHtmlCloudFolderImportEntry? skippedEntry;
      for (final entry in report.entries) {
        if (failedEntry == null && entry.importStatus?.name == 'failed') {
          failedEntry = entry;
        }
        if (skippedEntry == null &&
            entry.importStatus?.name == 'skippedExisting') {
          skippedEntry = entry;
        }
      }
      await _reloadItems();
      String message;
      if (importedCount > 0) {
        message =
            'Imported $importedCount CaptureClipper book${importedCount == 1 ? '' : 's'}.';
      } else if (failedEntry != null) {
        final label = '${failedEntry.folderName} — ${failedEntry.title}';
        final reason = failedEntry.reason?.trim().isNotEmpty == true
            ? failedEntry.reason!.trim()
            : 'Unknown reason';
        message = 'CaptureClipper import failed for $label: $reason';
      } else if (skippedEntry != null) {
        final label = '${skippedEntry.folderName} — ${skippedEntry.title}';
        final reason = skippedEntry.reason?.trim().isNotEmpty == true
            ? skippedEntry.reason!.trim()
            : 'Already imported';
        message = 'Already imported: $label. $reason';
      } else if (skippedCount > 0) {
        message = 'No new CaptureClipper imports were needed.';
      } else {
        message = 'No CaptureClipper import folders were selected.';
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CaptureClipper import failed: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _captureImportDialogVisible = false);
      }
      await _refreshCaptureImportReport(promptOnDiscovery: false);
    }
  }

  Future<void> _syncSelectionAndNavigation(
    List<LibraryCatalogItem> items, {
    required bool preferExistingSelection,
  }) async {
    if (items.isEmpty) {
      if (!mounted) return;
      setState(() {
        _selectedBookId = null;
      });
      return;
    }

    final existing = preferExistingSelection
        ? _firstWhereOrNull(items, (item) => item.id == _selectedBookId)
        : null;
    final selected = existing ?? _mostRecentItem(items) ?? items.first;
    if (selected.id != _selectedBookId) {
      if (!mounted) return;
      setState(() => _selectedBookId = selected.id);
    }
    _syncInitialLetterSelection(_filteredBooks);
  }

  Future<void> _openLibraryRootSetup() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const LibraryRootSetupScreen()),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _openELibrarySetup() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: _buildDownloadBooks));
    if (!mounted) return;
    await _reloadItems();
  }

  Future<void> _openBookReader(LibraryCatalogItem item) async {
    if (_openingBook) return;
    _openingBook = true;
    try {
      final resolvedItem =
          await _service.loadItemById(item.id, hydrateMetadata: false) ?? item;
      if (!mounted) return;
      if (!await ensureLibraryItemOpenable(context, resolvedItem)) return;
      if (!mounted) return;
      if (resolvedItem.isPdf && Platform.isMacOS) {
        await _openLibraryPdf(resolvedItem);
        return;
      }
      await Navigator.of(
        context,
        rootNavigator: !widget.compactSourcePane,
      ).push(
        MaterialPageRoute<void>(
          builder: (_) => LibraryBookReaderScreen(
            // Saved progress belongs to item. initialHref is reserved for a
            // deliberate navigation request, which bypasses paragraph resume.
            item: resolvedItem,
            embeddedInJournal: widget.compactSourcePane,
            onReturnToBible: widget.compactSourcePane
                ? null
                : _returnToBibleFromBookReader,
            themeMode: widget.themeMode,
            onThemeChanged: widget.onThemeChanged,
          ),
        ),
      );
      if (!mounted) return;
      await _reloadItems();
    } finally {
      _openingBook = false;
    }
  }

  Future<void> _openLibraryPdf(LibraryCatalogItem item) async {
    try {
      final root = await LibraryRootService.instance
          .accessibleLibraryRootPath();
      final file = root == null
          ? null
          : await LibraryRootService.instance.resolveExistingAssetFile(
              rootPath: root,
              relativePath: item.relativePath,
            );
      if (!mounted) return;
      if (file == null) {
        throw const FormatException(
          'Reconnect the Library Root to open this PDF.',
        );
      }
      final review = await reviewPdf(
        context,
        title: item.displayTitle,
        file: file,
      );
      if (mounted && review?.saved == true) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PDF copy saved.')));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open or save the PDF. $error')),
      );
    }
  }

  void _returnToBibleFromBookReader() {
    final navigator = Navigator.of(context, rootNavigator: true);
    final openBible = widget.onOpenBible;
    if (openBible != null) {
      if (navigator.canPop()) {
        navigator.pop();
      }
      openBible();
      return;
    }

    if (navigator.canPop()) {
      navigator.pop();
    }
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  Future<void> _openBibleApp() async {
    final openBible = widget.onOpenBible;
    if (openBible != null) {
      openBible();
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    await navigator.maybePop();
  }

  Future<void> _setFileTypeFilter(String value) async {
    final normalizedValue = normalizeLibraryMediaFilter(value);
    if (_fileTypeFilter == normalizedValue) return;
    setState(() {
      _fileTypeFilter = normalizedValue;
      _selectedInitialLetter = null;
      _tab = _LibraryTab.books;
    });
    await AppSettingsService.instance.saveElibraryMediaFilter(normalizedValue);
    await _syncSelectionAndNavigation(
      _filteredBooks,
      preferExistingSelection: true,
    );
  }

  Future<void> _setCollectionFilter(
    String value, {
    bool preserveLetterFilter = false,
  }) async {
    final normalizedValue = _normalizeCollectionFilterSelection(value);
    if (_collectionFilter == normalizedValue && _tab == _LibraryTab.books)
      return;
    setState(() {
      _collectionFilter = normalizedValue;
      if (!preserveLetterFilter) {
        _selectedInitialLetter = null;
      }
      _tab = _LibraryTab.books;
    });
    await AppSettingsService.instance.saveElibraryCollectionFilter(
      normalizedValue,
    );
    await _syncSelectionAndNavigation(
      _filteredBooks,
      preferExistingSelection: true,
    );
  }

  Future<void> _resetCollectionFilterToAll() {
    return _setCollectionFilter('all', preserveLetterFilter: true);
  }

  Future<void> _handleCollectionFilterSelected(String value) {
    if (value == 'top_shelf') {
      setState(() {
        _tab = _LibraryTab.topShelf;
        _selectedInitialLetter = null;
      });
      return _syncSelectionAndNavigation(
        _topShelfBooks,
        preferExistingSelection: true,
      );
    }
    if (_normalizeCollectionFilterSelection(value) == 'all') {
      return _resetCollectionFilterToAll();
    }
    return _setCollectionFilter(value);
  }

  void _setSearchQuery(String _) {
    // Typing only updates the field contents; the query is applied on submit.
  }

  void _applySearchQuery(String value) {
    final normalized = value.trim();
    if (!mounted) return;
    setState(() {
      _searchQuery = normalized;
    });
    _syncInitialLetterSelection(_filteredBooks);
  }

  void _applySearchQueryFromField() {
    _applySearchQuery(_searchController.text);
    _searchFocusNode.unfocus();
  }

  void _clearSearchQuery() {
    _searchController.clear();
    _applySearchQuery('');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
    });
  }

  String _normalizeCollectionFilterSelection(String value) {
    final trimmed = value.trim();
    final normalized = trimmed.toLowerCase();
    if (normalized.isEmpty ||
        normalized == 'all' ||
        normalized == 'all collections' ||
        normalized == 'all_collections') {
      return 'all';
    }
    return trimmed;
  }

  List<LibraryCatalogItem> get _topShelfBooks {
    final byId = {for (final item in _items) item.id: item};
    final query = compactLibrarySearchText(_searchQuery);
    return [
      for (final id in _topShelfIds)
        if (byId[id] != null &&
            (query.isEmpty ||
                libraryCatalogSearchTextForItem(byId[id]!).contains(query)))
          byId[id]!,
    ];
  }

  Future<List<String>> _preferAcceptedPpShelf(
    List<String> ids,
    List<LibraryCatalogItem> items,
  ) async {
    final accepted = items
        .where((item) => libraryUsesPpListeningEdition(item.fileHash))
        .firstOrNull;
    final next = libraryPreferredPpShelf(ids, accepted?.id);
    if (identical(next, ids)) return ids;
    try {
      await AppSettingsService.instance.saveRawSetting(
        'elibrary_top_shelf_v1',
        jsonEncode(next),
      );
    } catch (_) {
      return ids;
    }
    return next;
  }

  Future<void> _showTopShelfMenu(LibraryCatalogItem item) async {
    final present = _topShelfIds.contains(item.id);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(item.displayTitle),
              subtitle: const Text('Top Shelf'),
            ),
            ListTile(
              leading: Icon(present ? Icons.star_border : Icons.star),
              title: Text(
                present ? 'Remove from Top Shelf' : 'Add to Top Shelf',
              ),
              onTap: () => Navigator.pop(context, 'toggle'),
            ),
            if (present && _topShelfIds.indexOf(item.id) > 0)
              ListTile(
                leading: const Icon(Icons.arrow_upward),
                title: const Text('Move earlier'),
                onTap: () => Navigator.pop(context, 'earlier'),
              ),
            if (present &&
                _topShelfIds.indexOf(item.id) < _topShelfIds.length - 1)
              ListTile(
                leading: const Icon(Icons.arrow_downward),
                title: const Text('Move later'),
                onTap: () => Navigator.pop(context, 'later'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    // Another library view may have updated the shelf since this view loaded.
    // Apply this action to the saved list, rather than overwriting its books.
    final saved = await AppSettingsService.instance.loadRawSetting(
      'elibrary_top_shelf_v1',
    );
    if (!mounted) return;
    List<String> ids;
    try {
      ids = (jsonDecode(saved ?? '[]') as List)
          .whereType<String>()
          .toSet()
          .toList();
    } catch (_) {
      ids = List<String>.of(_topShelfIds);
    }
    if (action == 'toggle') {
      if (present) {
        ids.remove(item.id);
      } else {
        if (!ids.contains(item.id)) ids.add(item.id);
      }
    } else {
      final old = ids.indexOf(item.id);
      final next = old + (action == 'earlier' ? -1 : 1);
      if (old < 0 || next < 0 || next >= ids.length) return;
      ids.removeAt(old);
      ids.insert(next, item.id);
    }
    try {
      await AppSettingsService.instance.saveRawSetting(
        'elibrary_top_shelf_v1',
        jsonEncode(ids),
      );
      if (mounted) setState(() => _topShelfIds = ids);
      unawaited(WatchLibraryCatalog.refresh());
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Top Shelf could not be saved.')),
        );
    }
  }

  void _setTab(_LibraryTab tab) {
    setState(() => _tab = tab);
    if (tab == _LibraryTab.books) {
      _syncInitialLetterSelection(_filteredBooks);
    }
  }

  void _setView(_LibraryView view) {
    setState(() => _view = view);
  }

  Future<void> _setCoverSize(_LibraryCoverSize size) async {
    if (size == _coverSize) return;
    setState(() => _coverSize = size);
    try {
      await AppSettingsService.instance.saveRawSetting(
        _coverSizeSetting,
        size.name,
      );
    } catch (_) {
      if (!mounted || size != _coverSize) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the cover size.')),
      );
    }
  }

  void _setInitialLetter(String? letter) {
    setState(() => _selectedInitialLetter = letter);
  }

  Future<void> _selectBook(LibraryCatalogItem item) async {
    if (_openingBook) return;
    setState(() => _selectedBookId = item.id);
    final availability = libraryItemAvailability(item);
    if (!availability.isAvailable) {
      await _handleUnavailableBookSelected(item, availability);
      return;
    }
    await _openBookReader(item);
  }

  Future<void> _handleUnavailableBookSelected(
    LibraryCatalogItem item,
    LibraryItemAvailability availability,
  ) async {
    final canRetry = libraryItemSupportsRetryDownload(item);
    final action = await showLibraryUnavailableBookDialog(
      context,
      item: item,
      availability: availability,
      canRetry: canRetry,
    );
    if (!mounted ||
        action != LibraryUnavailableBookDialogAction.retryDownload) {
      return;
    }
    await _retryUnavailableBookDownload(item);
  }

  Future<void> _retryUnavailableBookDownload(LibraryCatalogItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Retrying download for "${item.displayTitle}"…')),
    );
    LibraryItemRetryDownloadResult result;
    try {
      result = await LibraryItemRetryDownloadService.instance.retry(
        libraryItemId: item.id,
        collectionName: item.collectionName ?? '',
        relativePath: item.relativePath,
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Retry failed: $error')));
      return;
    }
    if (!mounted) return;
    await _reloadItems();
    if (!mounted) return;
    if (result.succeeded) {
      messenger.showSnackBar(
        SnackBar(content: Text('"${item.displayTitle}" is now available.')),
      );
      final refreshed = _firstWhereOrNull(_items, (i) => i.id == item.id);
      if (refreshed != null) {
        await _openBookReader(refreshed);
      }
      return;
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'The retry did not produce a readable copy. The source may still '
          'be unavailable.',
        ),
      ),
    );
  }

  // Filtering/sorting a large catalog (e.g. "All Collections") is CPU work
  // that used to re-run several times per tap: once from the selection
  // handler, again inside _syncSelectionAndNavigation, and again during the
  // subsequent build(). Memoizing on the inputs collapses those repeats back
  // down to a single computation per actual change.
  List<LibraryCatalogItem>? _filteredBooksCache;
  ({
    List<LibraryCatalogItem> items,
    String fileTypeFilter,
    String collectionFilter,
    String? selectedInitialLetter,
    String searchQuery,
  })?
  _filteredBooksCacheKey;

  List<LibraryCatalogItem> get _filteredBooks {
    final key = (
      items: _items,
      fileTypeFilter: _fileTypeFilter,
      collectionFilter: _collectionFilter,
      selectedInitialLetter: _selectedInitialLetter,
      searchQuery: _searchQuery,
    );
    final cached = _filteredBooksCache;
    if (cached != null && _filteredBooksCacheKey == key) {
      return cached;
    }

    final query = compactLibrarySearchText(_searchQuery);
    final initial = query.isEmpty
        ? _selectedInitialLetter?.trim().toUpperCase()
        : null;
    final sortByAuthorFirst =
        _collectionFilter.trim().toLowerCase() == 'adventist_pioneer_library';
    final filtered = _items.where((item) {
      if (!_matchesFileTypeFilter(item, _fileTypeFilter)) return false;
      if (!libraryItemMatchesCollectionFilter(item, _collectionFilter)) {
        return false;
      }
      if (!_matchesInitialLetter(item, initial)) return false;
      if (query.isEmpty) return true;
      final haystack = libraryCatalogSearchTextForItem(item);
      return haystack.contains(query);
    }).toList();
    // Build natural-sort keys once per item. The comparator runs O(n log n)
    // times, so tokenizing titles/authors inside it made expanding from the
    // Pioneer subset to All Collections especially costly on Android.
    final keyed =
        <
          ({
            LibraryCatalogItem item,
            List<({String text, int? number})> title,
            List<({String text, int? number})> author,
          })
        >[
          for (final item in selectDistinctLibraryFiles(filtered))
            (
              item: item,
              title: _naturalSortKey(_sortableTitle(item.displayTitle)),
              author: _naturalSortKey(item.displayAuthor),
            ),
        ];
    keyed.sort((a, b) {
      if (sortByAuthorFirst) {
        final authorCompare = _compareNaturalSortKeys(a.author, b.author);
        if (authorCompare != 0) return authorCompare;
      }
      final titleCompare = _compareNaturalSortKeys(a.title, b.title);
      if (titleCompare != 0) return titleCompare;
      final authorCompare = _compareNaturalSortKeys(a.author, b.author);
      if (authorCompare != 0) return authorCompare;
      return (a.item.lastOpened ??
              a.item.dateAdded ??
              DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(
            b.item.lastOpened ??
                b.item.dateAdded ??
                DateTime.fromMillisecondsSinceEpoch(0),
          );
    });
    final sorted = [for (final entry in keyed) entry.item];
    _filteredBooksCacheKey = key;
    _filteredBooksCache = sorted;
    return sorted;
  }

  List<LibraryCatalogItem> get _recentBooks {
    return selectRecentLibraryItems(_items, searchQuery: _searchQuery);
  }

  String _recentEmptyMessage() {
    if (_searchQuery.trim().isNotEmpty) {
      return 'No recently opened items match "${_searchQuery.trim()}".';
    }
    return 'No recently opened items yet. Books you open will appear here.';
  }

  bool _matchesInitialLetter(
    LibraryCatalogItem item,
    String? selectedInitialLetter,
  ) {
    if (selectedInitialLetter == null || selectedInitialLetter.trim().isEmpty) {
      return true;
    }
    final title = _sortableTitle(item.displayTitle);
    if (title.isEmpty) return false;
    final firstChar = title[0].toUpperCase();
    if (selectedInitialLetter == '#') {
      return RegExp(r'^[0-9]').hasMatch(title);
    }
    return firstChar == selectedInitialLetter;
  }

  String _booksEmptyMessage() {
    if (_items.isEmpty) {
      return 'No library items are indexed yet.';
    }

    final query = _searchQuery.trim();
    if (query.isNotEmpty) {
      return 'No library items match "$query".';
    }

    final hasCollectionFilter = _collectionFilter.trim().toLowerCase() != 'all';
    final hasFileTypeFilter = _fileTypeFilter.trim().toLowerCase() != 'all';
    final hasLetterFilter =
        _selectedInitialLetter != null &&
        _selectedInitialLetter!.trim().isNotEmpty;
    if (hasCollectionFilter || hasFileTypeFilter || hasLetterFilter) {
      return 'No library items match the current filters.';
    }

    return 'No library items match the current filters.';
  }

  List<String> get _availableInitialLetters {
    final letters = _filteredBooks
        .map((item) {
          final title = _sortableTitle(item.displayTitle);
          if (title.isEmpty) return null;
          final first = title[0].toUpperCase();
          return RegExp(r'^[A-Z]').hasMatch(first) ? first : '#';
        })
        .whereType<String>()
        .toSet()
        .toList();
    letters.sort();
    return letters;
  }

  List<LibraryCollectionFilterOption> get _availableCollectionFilters {
    final discovered = buildLibraryCollectionFilterOptions(_items)
        .where(
          (option) =>
              option.value == 'all' ||
              _supportedCollectionFilterValues.contains(option.value),
        )
        .toList(growable: false);
    final hasCommentaries = discovered.any(
      (option) => option.value == 'egw_commentaries',
    );
    if (hasCommentaries) {
      return discovered;
    }
    return <LibraryCollectionFilterOption>[
      ...discovered,
      const LibraryCollectionFilterOption(
        value: 'egw_commentaries',
        label: 'EGW Commentaries',
      ),
    ];
  }

  void _syncInitialLetterSelection(List<LibraryCatalogItem> books) {
    final selected = _selectedInitialLetter?.trim().toUpperCase();
    if (selected == null || selected.isEmpty) {
      return;
    }
    final available = books
        .map((item) {
          final title = _sortableTitle(item.displayTitle);
          if (title.isEmpty) return null;
          final first = title[0].toUpperCase();
          return RegExp(r'^[A-Z]').hasMatch(first) ? first : '#';
        })
        .whereType<String>()
        .toSet()
        .toList();
    if (!available.contains(selected)) {
      if (!mounted) return;
      setState(() => _selectedInitialLetter = null);
    }
  }

  bool _matchesFileTypeFilter(
    LibraryCatalogItem item,
    String selectedFileType,
  ) {
    final normalized = selectedFileType.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'all') return true;
    if (normalized == 'epubs') return item.isEpub;
    if (normalized == 'pdfs') return item.isPdf;
    return true;
  }

  LibraryCatalogItem? _mostRecentItem(List<LibraryCatalogItem> items) {
    if (items.isEmpty) return null;
    final sorted = [...items];
    sorted.sort((a, b) {
      final left =
          b.lastOpened ?? b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right =
          a.lastOpened ?? a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      return left.compareTo(right);
    });
    return sorted.first;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = theme.scaffoldBackgroundColor;
    final cardBackground = _librarySurfaceLowColor(theme);
    final selection = _selection;
    final collectionOptions = _availableCollectionFilters;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      backgroundColor: background,
      body: LibraryFontScaleScope(
        scale: _viewerFontScale,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(widget.compactSourcePane ? 8 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.compactSourcePane) ...[
                  _LibraryHeader(
                    selection: selection,
                    captureImportReport: _captureImportReport,
                    captureImportLoading: _loadingCaptureImports,
                    onOpenBible: _openBibleApp,
                    onOpenLibraryRootSetup: _openLibraryRootSetup,
                    onOpenELibrarySetup: _openELibrarySetup,
                    onOpenCaptureImports: _openCaptureImports,
                  ),
                  const ELibraryDownloadIndicator(),
                  OptionalLibraryDownloadCard(
                    onReady: () => unawaited(_reloadItems()),
                  ),
                  BundledAudioStatus(
                    sourceHashes: _items
                        .where(libraryItemIsNormallyReadable)
                        .map((item) => item.fileHash)
                        .whereType<String>()
                        .toSet(),
                  ),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cardBackground,
                      borderRadius: BorderRadius.circular(26),
                      border: widget.compactSourcePane
                          ? null
                          : Border.all(color: _libraryOutlineColor(theme)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(
                        widget.compactSourcePane ? 4 : 12,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth;
                          final scrollControls =
                              (width < 600 && keyboardInset > 0) ||
                              constraints.maxHeight < 220;
                          final catalogPane = AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: switch (_tab) {
                              _LibraryTab.topShelf => _LibraryPane(
                                key: const ValueKey('top-shelf'),
                                books: _topShelfBooks,
                                selectedBookId: _selectedBookId,
                                view: _view,
                                coverSize: _coverSize,
                                onSelectBook: _selectBook,
                                onLongPressBook: (item) =>
                                    unawaited(_showTopShelfMenu(item)),
                                isEmptyMessage:
                                    'Your Top Shelf is empty. Open All Books and long-press a book to add it.',
                              ),
                              _LibraryTab.books => _LibraryPane(
                                key: const ValueKey('books'),
                                books: _filteredBooks,
                                selectedBookId: _selectedBookId,
                                view: _view,
                                coverSize: _coverSize,
                                onSelectBook: _selectBook,
                                onLongPressBook: (item) =>
                                    unawaited(_showTopShelfMenu(item)),
                                isEmptyMessage: _booksEmptyMessage(),
                              ),
                              _LibraryTab.recent => _RecentPane(
                                key: const ValueKey('recent'),
                                books: _recentBooks,
                                selectedBookId: _selectedBookId,
                                onSelectBook: _selectBook,
                                onLongPressBook: (item) =>
                                    unawaited(_showTopShelfMenu(item)),
                                isEmptyMessage: _recentEmptyMessage(),
                              ),
                            },
                          );

                          if (widget.compactSourcePane) {
                            return Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _CollectionFilterMenu(
                                        currentValue: switch (_tab) {
                                          _LibraryTab.topShelf => 'top_shelf',
                                          _LibraryTab.recent =>
                                            'journal_recent',
                                          _LibraryTab.books =>
                                            _collectionFilter,
                                        },
                                        options: [
                                          const LibraryCollectionFilterOption(
                                            value: 'top_shelf',
                                            label: 'Top Shelf',
                                          ),
                                          ...collectionOptions,
                                          const LibraryCollectionFilterOption(
                                            value: 'journal_recent',
                                            label: 'Recent',
                                          ),
                                        ],
                                        onSelected: (value) {
                                          if (value == 'journal_recent') {
                                            _setTab(_LibraryTab.recent);
                                          } else {
                                            _handleCollectionFilterSelected(
                                              value,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                    if (_tab != _LibraryTab.recent &&
                                        _view == _LibraryView.shelf)
                                      _CoverSizeMenu(
                                        size: _coverSize,
                                        onSelected: _setCoverSize,
                                        iconOnly: true,
                                      ),
                                    IconButton(
                                      tooltip: 'Find book or title',
                                      icon: Icon(
                                        _showSourceSearch
                                            ? Icons.search_off
                                            : Icons.search,
                                      ),
                                      onPressed: () {
                                        setState(
                                          () => _showSourceSearch =
                                              !_showSourceSearch,
                                        );
                                        if (_showSourceSearch) {
                                          _searchFocusNode.requestFocus();
                                        } else {
                                          _searchFocusNode.unfocus();
                                          _searchController.clear();
                                          _applySearchQuery('');
                                        }
                                      },
                                    ),
                                    PopupMenuButton<VoidCallback>(
                                      tooltip: 'eLibrary options',
                                      onSelected: (action) => action(),
                                      itemBuilder: (context) => [
                                        PopupMenuItem(
                                          value: () =>
                                              showLibraryCatalogSearchDialog(
                                                this.context,
                                                fontScale: _viewerFontScale,
                                                embeddedInJournal: true,
                                              ),
                                          child: const Text('Search book text'),
                                        ),
                                        PopupMenuItem(
                                          value: () => _setView(
                                            _view == _LibraryView.shelf
                                                ? _LibraryView.list
                                                : _LibraryView.shelf,
                                          ),
                                          child: Text(
                                            _view == _LibraryView.shelf
                                                ? 'List view'
                                                : 'Shelf view',
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: () =>
                                              Navigator.of(this.context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) => LibraryScreen(
                                                    themeMode: widget.themeMode,
                                                    onThemeChanged:
                                                        widget.onThemeChanged,
                                                  ),
                                                ),
                                              ),
                                          child: const Text(
                                            'Full eLibrary controls',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (_showSourceSearch) ...[
                                  const SizedBox(height: 4),
                                  _SearchField(
                                    key: _searchFieldKey,
                                    controller: _searchController,
                                    focusNode: _searchFocusNode,
                                    onChanged: _setSearchQuery,
                                    onSubmitted: (_) =>
                                        _applySearchQueryFromField(),
                                    onApply: _applySearchQueryFromField,
                                    onClear: _clearSearchQuery,
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Expanded(child: catalogPane),
                              ],
                            );
                          }

                          final titleSearchWidth = width >= 820
                              ? (width * .34).clamp(300.0, 500.0).toDouble()
                              : width;
                          final catalogControls = <Widget>[
                            Wrap(
                              key: const ValueKey('library-catalog-toolbar'),
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _TabSelector(
                                  selectedTab: _tab,
                                  onChanged: _setTab,
                                ),
                                if (_tab != _LibraryTab.recent)
                                  _ViewToggleRow(
                                    view: _view,
                                    onViewChanged: _setView,
                                  ),
                                if (_tab != _LibraryTab.recent &&
                                    _view == _LibraryView.shelf)
                                  _CoverSizeMenu(
                                    size: _coverSize,
                                    onSelected: _setCoverSize,
                                  ),
                                SizedBox(
                                  width: titleSearchWidth,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _SearchField(
                                          key: _searchFieldKey,
                                          controller: _searchController,
                                          focusNode: _searchFocusNode,
                                          onChanged: _setSearchQuery,
                                          onSubmitted: (_) =>
                                              _applySearchQueryFromField(),
                                          onApply: _applySearchQueryFromField,
                                          onClear: _clearSearchQuery,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _SearchTextButton(
                                        iconOnly: width < 400,
                                        onPressed: () =>
                                            showLibraryCatalogSearchDialog(
                                              context,
                                              fontScale: _viewerFontScale,
                                              onReturnToBible:
                                                  _returnToBibleFromBookReader,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_tab == _LibraryTab.books)
                                  SizedBox(
                                    width: math.min(width, 400.0),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: _CollectionFilterMenu(
                                            currentValue: _collectionFilter,
                                            options: collectionOptions,
                                            onSelected:
                                                _handleCollectionFilterSelected,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        _FileTypeFilterMenu(
                                          currentValue: _fileTypeFilter,
                                          onSelected: _setFileTypeFilter,
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            if (_tab == _LibraryTab.books &&
                                _availableInitialLetters.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _AlphabetStrip(
                                selectedInitialLetter: _selectedInitialLetter,
                                availableInitialLetters:
                                    _availableInitialLetters,
                                onChanged: _setInitialLetter,
                              ),
                            ],
                            const SizedBox(height: 8),
                          ];

                          if (_loading) {
                            return Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 520,
                                ),
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const CircularProgressIndicator(),
                                        const SizedBox(height: 16),
                                        Text(
                                          _loadingStatus,
                                          textAlign: TextAlign.center,
                                        ),
                                        if (_loadingError != null) ...[
                                          const SizedBox(height: 12),
                                          SelectableText(
                                            _loadingError!,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: theme.colorScheme.error,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 16),
                                        Wrap(
                                          spacing: 12,
                                          runSpacing: 12,
                                          alignment: WrapAlignment.center,
                                          children: [
                                            FilledButton(
                                              onPressed: _load,
                                              child: const Text('Retry'),
                                            ),
                                            OutlinedButton(
                                              onPressed: _openELibrarySetup,
                                              child: const Text(
                                                'Download Books',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          if (scrollControls) {
                            // A focused text field must stay reachable above
                            // the keyboard, so controls and results scroll
                            // together as a single unit here.
                            return CustomScrollView(
                              key: const ValueKey('library-standard-layout'),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.manual,
                              slivers: [
                                SliverToBoxAdapter(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: catalogControls,
                                  ),
                                ),
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: SizedBox(
                                    height: constraints.maxHeight
                                        .clamp(180.0, 360.0)
                                        .toDouble(),
                                    child: catalogPane,
                                  ),
                                ),
                              ],
                            );
                          }

                          // A fixed toolbar keeps the viewport stable while
                          // swiping through covers in a short window.
                          return Column(
                            key: const ValueKey('library-standard-layout'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ...catalogControls,
                              Expanded(child: catalogPane),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
