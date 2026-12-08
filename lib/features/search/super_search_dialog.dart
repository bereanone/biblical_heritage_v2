import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/database/study_bible_database.dart';
import '../../core/input/dictation_text_field.dart';
import '../library/data/library_catalog_service.dart';
import '../library/presentation/library_book_reader_screen.dart';
import '../library/presentation/library_item_open_guard.dart';
import '../reader/presentation/bible_explorer_screen.dart';
import '../reader/presentation/bible_visible_location_controller.dart';
import 'search_highlight_helper.dart';

Future<void> showSuperSearchDialog(
  BuildContext context, {
  String initialQuery = '',
  bool embeddedInJournal = false,
}) => showDialog<void>(
  context: context,
  useRootNavigator: !embeddedInJournal,
  builder: (context) => SuperSearchDialog(
    initialQuery: initialQuery,
    searchBible: (query, limit) =>
        StudyBibleDatabase.instance.searchPassages(query, limit: limit),
    searchLibrary: (query, limit) => LibraryCatalogService.instance
        .searchContent(query: query, limit: limit),
    openVerse: (verse) => BibleExplorerScreen.openCitedVerse(
      context,
      BibleVisibleLocation(
        blockId: verse.blockId,
        bookNumber: verse.bookNumber,
        chapter: verse.chapter,
        verse: verse.verse,
      ),
      returnLabel: 'Back to Super Search',
    ),
    openLibrary: (result, query) async {
      final item =
          await LibraryCatalogService.instance.loadItemById(result.item.id) ??
          result.item;
      if (!context.mounted || !await ensureLibraryItemOpenable(context, item)) {
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LibraryBookReaderScreen(
            item: item,
            searchTarget: result.targetForQuery(query),
            searchQuery: query,
            highlightTerms: extractSearchHighlightTerms(query),
            backLabel: 'Back to Super Search',
            embeddedInJournal: embeddedInJournal,
          ),
        ),
      );
    },
  ),
);

enum _SearchScope { all, bible, library }

class SuperSearchDialog extends StatefulWidget {
  const SuperSearchDialog({
    super.key,
    this.initialQuery = '',
    required this.searchBible,
    required this.searchLibrary,
    required this.openVerse,
    required this.openLibrary,
  });

  final String initialQuery;
  final Future<PassageSearchResponse> Function(String query, int limit)
  searchBible;
  final Future<List<LibraryCatalogSearchResult>> Function(
    String query,
    int limit,
  )
  searchLibrary;
  final Future<void> Function(PassageSearchResult verse) openVerse;
  final Future<void> Function(LibraryCatalogSearchResult result, String query)
  openLibrary;

  @override
  State<SuperSearchDialog> createState() => _SuperSearchDialogState();
}

class _SuperSearchDialogState extends State<SuperSearchDialog> {
  static const _pageSize = 20;
  static const _previewSize = 4;
  late final _input = TextEditingController(text: widget.initialQuery);
  _SearchScope _scope = _SearchScope.all;
  String _query = '';
  List<String> _terms = const [];
  int _bibleLimit = _pageSize;
  int _libraryLimit = _pageSize;
  int _request = 0;
  final _scroll = ScrollController();
  bool _opening = false;
  String? _openError;
  Future<PassageSearchResponse>? _bible;
  Future<List<LibraryCatalogSearchResult>>? _library;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _search() {
    final terms = extractSearchHighlightTerms(_input.text);
    final query = terms.map((term) => '"$term"').join(' ');
    FocusScope.of(context).unfocus();
    setState(() {
      _request++;
      _query = query;
      _openError = null;
      _terms = terms;
      _bibleLimit = _pageSize;
      _libraryLimit = _pageSize;
      _bible = query.isEmpty ? null : widget.searchBible(query, _bibleLimit);
      _library = query.isEmpty
          ? null
          : widget.searchLibrary(query, _libraryLimit + 1);
    });
  }

  void _loadMoreBible() => setState(() {
    _bibleLimit += _pageSize;
    _bible = widget.searchBible(_query, _bibleLimit);
  });

  void _loadMoreLibrary() => setState(() {
    _libraryLimit += _pageSize;
    _library = widget.searchLibrary(_query, _libraryLimit + 1);
  });

  Future<void> _open(Future<void> Function() action) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _openError = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() => _openError = 'Could not open this search result.');
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Widget _section<T>({
    required String title,
    required AsyncSnapshot<T> snapshot,
    required int count,
    required Widget Function(int) tile,
    String? moreLabel,
    VoidCallback? more,
  }) {
    final pending = snapshot.connectionState == ConnectionState.waiting;
    final theme = Theme.of(context);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
        if (count > 0)
          SliverList.builder(
            itemCount: count,
            itemBuilder: (_, index) => tile(index),
          )
        else if (!pending && !snapshot.hasError)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('No matches.'),
            ),
          ),
        if (pending)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: LinearProgressIndicator(),
            ),
          )
        else if (snapshot.hasError)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('Could not search this source. Try searching again.'),
            ),
          )
        else if (more != null)
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: more, child: Text(moreLabel!)),
            ),
          ),
      ],
    );
  }

  Widget _snippet(String text, {String? location}) => Text.rich(
    TextSpan(
      children: [
        if (location != null && location.isNotEmpty)
          TextSpan(text: '$location\n'),
        ...buildHighlightedSearchSpans(text, _terms),
      ],
    ),
    maxLines: 4,
    overflow: TextOverflow.ellipsis,
  );

  void _selectScope(_SearchScope scope) {
    if (scope == _scope) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _scope = scope);
  }

  Widget _bibleResults() => SliverOffstage(
    offstage: _scope == _SearchScope.library,
    sliver: FutureBuilder(
      future: _bible,
      builder: (context, snapshot) {
        final response = snapshot.data;
        final verses = response?.results ?? const <PassageSearchResult>[];
        final preview = _scope == _SearchScope.all;
        final visible = preview
            ? verses.take(_previewSize).length
            : verses.length;
        return _section(
          title: 'Bible (KJV)',
          snapshot: snapshot,
          count: visible,
          moreLabel: preview ? 'See Bible results' : 'More Bible results',
          more: visible < (response?.totalCount ?? 0)
              ? preview
                    ? () => _selectScope(_SearchScope.bible)
                    : _loadMoreBible
              : null,
          tile: (index) {
            final verse = verses[index];
            return ListTile(
              enabled: !_opening,
              title: Text('${verse.bookName} ${verse.chapter}:${verse.verse}'),
              subtitle: _snippet(verse.text),
              onTap: () => _open(() => widget.openVerse(verse)),
            );
          },
        );
      },
    ),
  );

  Widget _libraryResults() => SliverOffstage(
    offstage: _scope == _SearchScope.bible,
    sliver: FutureBuilder(
      future: _library,
      builder: (context, snapshot) {
        final hits = snapshot.data ?? const <LibraryCatalogSearchResult>[];
        final preview = _scope == _SearchScope.all;
        final visible = hits
            .take(preview ? _previewSize : _libraryLimit)
            .length;
        return _section(
          title: 'eLibrary',
          snapshot: snapshot,
          count: visible,
          moreLabel: preview ? 'See eLibrary results' : 'More eLibrary results',
          more: visible < hits.length
              ? preview
                    ? () => _selectScope(_SearchScope.library)
                    : _loadMoreLibrary
              : null,
          tile: (index) {
            final hit = hits[index];
            return ListTile(
              enabled: !_opening,
              title: Text(hit.item.displayTitle),
              subtitle: _snippet(hit.snippet, location: hit.locationText),
              onTap: () => _open(() => widget.openLibrary(hit, _query)),
            );
          },
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasQuery = _query.isNotEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      backgroundColor: theme.colorScheme.surface,
      child: SizedBox(
        width: 720,
        height: 680,
        child: Column(
          children: [
            ListTile(
              leading: IconButton(
                tooltip: 'Close Super Search',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
              title: Text('Super Search', style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DictationTextField(
                controller: _input,
                autofocus: true,
                dictationLabel: 'Dictate Super Search',
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: 'Search Bible and eLibrary',
                  hintText: 'Words or "exact phrases"',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Run Super Search',
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
            ),
            if (hasQuery)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final (scope, label) in const [
                        (_SearchScope.all, 'All'),
                        (_SearchScope.bible, 'Bible'),
                        (_SearchScope.library, 'eLibrary'),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _scope == scope,
                          selectedColor: theme.colorScheme.primary,
                          checkmarkColor: theme.colorScheme.onPrimary,
                          labelStyle: TextStyle(
                            color: _scope == scope
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                          onSelected: (_) => _selectScope(scope),
                        ),
                    ],
                  ),
                ),
              ),
            if (_openError case final message?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  message,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Expanded(
              child: hasQuery
                  ? CustomScrollView(
                      key: ValueKey(_request),
                      controller: _scroll,
                      slivers: [
                        _bibleResults(),
                        _libraryResults(),
                        const SliverPadding(
                          padding: EdgeInsets.only(bottom: 12),
                        ),
                      ],
                    )
                  : const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Search Scripture, commentaries, and other eLibrary works.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
