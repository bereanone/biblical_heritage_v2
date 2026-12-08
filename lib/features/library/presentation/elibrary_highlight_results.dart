import 'dart:async';

import 'package:flutter/material.dart';

import '../../reader/data/highlight_groups_repository.dart';
import '../data/elibrary_markup_repository.dart';
import '../data/library_catalog_service.dart';
import '../data/library_search_navigation_target.dart';
import 'library_book_reader_screen.dart';
import 'library_item_open_guard.dart';

class ElibraryHighlightResults extends StatefulWidget {
  const ElibraryHighlightResults({
    super.key,
    required this.group,
    required this.groups,
  });

  final HighlightGroupRecord group;
  final List<HighlightGroupRecord> groups;

  @override
  State<ElibraryHighlightResults> createState() =>
      _ElibraryHighlightResultsState();
}

enum _HighlightAction { move, trash }

class _ElibraryHighlightResultsState extends State<ElibraryHighlightResults> {
  final _repository = ElibraryMarkupRepository();
  late Future<List<ElibraryMarkupRecord>> _matches = _load();
  String? _message;
  VoidCallback? _undo;

  List<HighlightGroupRecord> get _otherColors => widget.groups
      .where(
        (group) =>
            group.colorHex.toUpperCase() != widget.group.colorHex.toUpperCase(),
      )
      .toList(growable: false);

  Future<List<ElibraryMarkupRecord>> _load() =>
      _repository.loadHighlightsByColor(widget.group.colorHex);

  Future<void> _open(ElibraryMarkupRecord markup) async {
    final item = await LibraryCatalogService.instance.loadItemById(
      markup.libraryItemId,
    );
    if (!mounted) return;
    if (item == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This book is unavailable. Its highlighted text is saved here.',
          ),
        ),
      );
      return;
    }
    if (!await ensureLibraryItemOpenable(context, item) || !mounted) return;
    final canonical = markup.epubHref.startsWith('canonical:');
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LibraryBookReaderScreen(
          item: item,
          enableCanonicalReader: canonical,
          initialHref: canonical ? null : markup.epubHref,
          initialMarkupBlockIndex: canonical ? null : markup.startBlockIndex,
          searchTarget: canonical
              ? LibrarySearchNavigationTarget(
                  libraryItemId: item.id,
                  textBlockId: 0,
                  canonicalBlockId: markup.epubHref.substring(
                    'canonical:'.length,
                  ),
                  href: '',
                  paragraphIndex: 0,
                  stableSourceReference: markup.refStart,
                )
              : null,
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _matches = _load();
      });
    }
  }

  Future<void> _manage(
    ElibraryMarkupRecord markup,
    _HighlightAction action,
  ) async {
    try {
      if (action == _HighlightAction.move) {
        final group = await showDialog<HighlightGroupRecord>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Move highlight to group'),
            children: [
              for (final group in _otherColors)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(group),
                  child: Text(group.name),
                ),
            ],
          ),
        );
        if (!mounted || group == null) return;
        final updated = await _repository.moveHighlightToColor(
          markup,
          group.colorHex,
        );
        _refresh(
          updated == null
              ? 'This highlight has already changed.'
              : 'Highlight moved to ${group.name}.',
        );
      } else {
        final archived = await _repository.moveHighlightToTrash(markup);
        _refresh(
          archived == null
              ? 'This highlight has already changed.'
              : 'Highlight moved to Trash.',
          undo: archived == null ? null : () => unawaited(_restore(archived)),
        );
      }
    } catch (error) {
      _refresh('Could not update this highlight.');
    }
  }

  Future<void> _restore(ElibraryMarkupRecord markup) async {
    try {
      final restored = await _repository.restoreHighlight(markup);
      _refresh(
        restored == null
            ? 'This highlight has already changed.'
            : 'Highlight restored.',
      );
    } catch (error) {
      _refresh('Could not restore this highlight.');
    }
  }

  void _refresh(String message, {VoidCallback? undo}) {
    if (!mounted) return;
    setState(() {
      _matches = _load();
      _message = message;
      _undo = undo;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (_message case final message?)
        ListTile(
          dense: true,
          title: Text(message),
          trailing: _undo == null
              ? null
              : TextButton(onPressed: _undo, child: const Text('Undo')),
        ),
      Expanded(child: _buildResults()),
    ],
  );

  Widget _buildResults() => FutureBuilder(
    future: _matches,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Could not load eLibrary highlights.'));
      }
      final matches = snapshot.data;
      if (matches == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (matches.isEmpty) {
        return const Center(
          child: Text('No eLibrary highlights in this color.'),
        );
      }
      return ListView.builder(
        itemCount: matches.length,
        itemBuilder: (context, index) {
          final markup = matches[index];
          final reference = markup.compactRef ?? markup.refStart;
          final title = markup.libraryTitle ?? reference ?? 'eLibrary passage';
          return ListTile(
            title: Text(title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reference == null || reference == title
                      ? markup.selectedTextSnapshot
                      : '$reference\n${markup.selectedTextSnapshot}',
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    IconButton(
                      onPressed: _otherColors.isEmpty
                          ? null
                          : () => _manage(markup, _HighlightAction.move),
                      tooltip: 'Move to Group',
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      onPressed: () => _manage(markup, _HighlightAction.trash),
                      tooltip: 'Move to Trash',
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ],
            ),
            onTap: () => _open(markup),
          );
        },
      );
    },
  );
}
