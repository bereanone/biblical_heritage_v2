import 'package:flutter/material.dart';

import '../data/journal_repository.dart';
import 'journal_document_search.dart';

/// Selects an existing manuscript without importing or modifying its content.
class JournalPdfSourceDialog extends StatefulWidget {
  const JournalPdfSourceDialog({
    super.key,
    required this.documents,
    this.currentDocumentId,
  });

  final List<JournalDocument> documents;
  final String? currentDocumentId;

  @override
  State<JournalPdfSourceDialog> createState() => _JournalPdfSourceDialogState();
}

class _JournalPdfSourceDialogState extends State<JournalPdfSourceDialog> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  JournalDocumentQuery _query = JournalDocumentQuery('');
  late final List<JournalDocumentSearchEntry> _entries =
      [...widget.documents.map(JournalDocumentSearchEntry.new)]..sort((a, b) {
        final current = widget.currentDocumentId;
        if (a.note.id == b.note.id) return 0;
        if (a.note.id == current) return -1;
        if (b.note.id == current) return 1;
        return b.note.updated.compareTo(a.note.updated);
      });

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _filter(String value) {
    setState(() => _query = JournalDocumentQuery(value));
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
    child: TextField(
      controller: _search,
      onChanged: _filter,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        labelText: 'Find manuscript',
        hintText: 'Title, filename or text',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear manuscript search',
                onPressed: () {
                  _search.clear();
                  _filter('');
                },
                icon: const Icon(Icons.clear),
              ),
      ),
    ),
  );

  Widget _document(JournalDocumentSearchEntry entry) => ListTile(
    leading: const Icon(Icons.description_outlined),
    title: Text(entry.title),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${entry.note.id == widget.currentDocumentId ? 'Current document · ' : ''}'
          '${entry.fileName ?? 'Journal document'}',
        ),
        if (!_query.isEmpty)
          Text(
            _query.preview(entry, locateMatch: true),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ),
    onTap: () => Navigator.pop(context, entry.note),
  );

  Widget _results() {
    final matches = _entries.where(_query.matches).toList();
    if (matches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _entries.isEmpty
                ? 'No Journal documents yet. Open or create a manuscript first.'
                : 'No manuscripts match your search.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Scrollbar(
      controller: _scroll,
      child: ListView.builder(
        controller: _scroll,
        itemCount: matches.length,
        itemBuilder: (_, index) => _document(matches[index]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text(
                'Choose the editable document',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (constraints.maxHeight >= 460)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  'Select the manuscript used to create this PDF. '
                  'The Read and Edit switch will remember it.',
                ),
              ),
            _searchField(),
            const Divider(height: 1),
            Expanded(child: _results()),
            const Divider(height: 1),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
