import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../pdf/pdf_review.dart';
import '../data/journal_repository.dart';
import 'journal_document_listing.dart';
import 'journal_document_rows.dart';
import 'journal_document_search.dart';
import 'journal_documents_controls.dart';
import 'journal_folder_name_dialog.dart';

enum JournalDocumentAction {
  open,
  openFile,
  openRecentPdf,
  openWordOrPdf,
  viewPdf,
  create,
  move,
  export,
}

typedef JournalDocumentChoice = ({
  JournalDocumentAction action,
  int? folderId,
  JournalDocument? document,
  RecentPdf? recentPdf,
});

class JournalDocumentsDialog extends StatefulWidget {
  const JournalDocumentsDialog({
    super.key,
    required this.repository,
    required this.current,
    required this.onTrash,
    required this.onLocations,
    this.recentPdfs,
    this.moving = false,
  });

  final JournalRepository repository;
  final JournalDocument? current;
  final Future<String?> Function(JournalDocument) onTrash;
  final Future<void> Function() onLocations;
  final Future<List<RecentPdf>>? recentPdfs;
  final bool moving;

  @override
  State<JournalDocumentsDialog> createState() => _JournalDocumentsDialogState();
}

class _JournalDocumentsDialogState extends State<JournalDocumentsDialog> {
  late int? folderId = widget.current?.folderId;
  late Future<List<JournalFolder>> folders = widget.repository.folders();
  late Future<List<JournalDocumentSearchEntry>> notes = widget.moving
      ? Future.value(const [])
      : _loadNotes();

  late String? _activeNoteId = widget.current?.id;
  final _searchController = TextEditingController();
  JournalDocumentQuery _query = JournalDocumentQuery('');
  DateTime? _date;
  bool _showTrash = false;
  JournalDocumentKind _kind = JournalDocumentKind.all;
  // Kept for the rest of the session, so the window reopens sorted the same.
  static JournalDocumentSort _sort = JournalDocumentSort.modified;
  String? _selectedKey;
  bool _changingNotes = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<JournalDocumentSearchEntry>> _loadNotes({
    bool trash = false,
  }) async {
    final documents = await (trash
        ? widget.repository.listTrash()
        : widget.repository.list());
    return documents.map(JournalDocumentSearchEntry.new).toList();
  }

  void _openTrash(bool value) {
    setState(() {
      _showTrash = value;
      _error = null;
      notes = _loadNotes(trash: value);
    });
  }

  Future<void> _changeTrash(JournalDocument note) async {
    if (_changingNotes) return;
    final restore = _showTrash;
    setState(() {
      _changingNotes = true;
      _error = null;
    });
    try {
      if (restore) {
        await widget.repository.restoreFromTrash(note.id);
      } else {
        _activeNoteId = await widget.onTrash(note);
      }
      if (mounted) _openTrash(restore);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = restore
              ? 'Could not restore the note.'
              : 'Could not move the note to Trash.',
        );
      }
    } finally {
      if (mounted) setState(() => _changingNotes = false);
    }
  }

  Future<void> _togglePin(JournalDocument note) async {
    if (_changingNotes) return;
    setState(() {
      _changingNotes = true;
      _error = null;
    });
    try {
      await widget.repository.setPinned(note.id, !note.pinned);
      if (mounted) setState(() => notes = _loadNotes());
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update the pin.');
    } finally {
      if (mounted) setState(() => _changingNotes = false);
    }
  }

  void _choose(
    JournalDocumentAction action, {
    JournalDocument? note,
    RecentPdf? recentPdf,
  }) {
    Navigator.of(context).pop((
      action: action,
      folderId: note == null ? folderId : note.folderId,
      document: note,
      recentPdf: recentPdf,
    ));
  }

  Future<void> _nameFolder({JournalFolder? folder}) async {
    final parent = folderId;
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => JournalFolderNameDialog(
        currentName: folder?.name,
        save: (name) => folder == null
            ? widget.repository.createFolder(name, parentId: parent)
            : widget.repository.renameFolder(folder.id, name),
      ),
    );
    if (changed == true && mounted) {
      setState(() => folders = widget.repository.folders());
    }
  }

  void _navigateTo(int? id) {
    setState(() {
      folderId = id;
      _searchController.clear();
      _query = JournalDocumentQuery('');
      _date = null;
      _selectedKey = null;
    });
  }

  Future<void> _pickDate(
    Set<DateTime> days, {
    required bool includesPdfs,
  }) async {
    FocusScope.of(context).unfocus();
    final orderedDays = days.toList()..sort();
    final selected = await showDatePicker(
      context: context,
      helpText: includesPdfs
          ? 'Find notes and PDFs by date'
          : 'Find notes by date',
      initialDate: days.contains(_date) ? _date! : orderedDays.last,
      firstDate: orderedDays.first,
      lastDate: orderedDays.last,
      selectableDayPredicate: days.contains,
    );
    if (selected != null && mounted && !_showTrash) {
      setState(() => _date = selected);
    }
  }

  void _setQuery(String value) => setState(() {
    _query = JournalDocumentQuery(value);
    _selectedKey = null;
  });

  String _folderPath(int? id, Map<int, JournalFolder> folders) {
    final names = <String>[];
    final visited = <int>{};
    var folder = folders[id];
    while (folder != null && visited.add(folder.id)) {
      names.add(folder.name);
      folder = folders[folder.parentId];
    }
    return ['Journal', ...names.reversed].join(' / ');
  }

  /// Opens a row's document or PDF.
  void _open(JournalListItem item) {
    switch (item) {
      case JournalNoteItem(:final entry):
        _choose(JournalDocumentAction.open, note: entry.note);
      case JournalPdfItem(:final pdf):
        _choose(JournalDocumentAction.openRecentPdf, recentPdf: pdf);
      case JournalFolderItem(:final folder):
        _navigateTo(folder.id);
    }
  }

  /// On a phone a tap opens, as in the Files app. On a wider screen the
  /// first click selects, and a second click (or a double-click, or Open)
  /// opens, as in Word and Pages.
  void _tap(JournalListItem item, {required bool phone}) {
    if (phone || _selectedKey == item.key) {
      _open(item);
    } else {
      setState(() => _selectedKey = item.key);
    }
  }

  Widget _row(
    BuildContext context,
    JournalListItem item, {
    required bool finding,
    required bool phone,
    required bool keyboardVisible,
    required Map<int, JournalFolder> folders,
  }) => switch (item) {
    JournalFolderItem(:final folder) => ListTile(
      dense: true,
      leading: const Icon(Icons.folder_outlined),
      title: Text(
        folder.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _navigateTo(folder.id),
    ),
    JournalPdfItem(:final pdf) => _pdfRow(context, item, pdf, phone: phone),
    JournalNoteItem(:final entry) => _noteRow(
      context,
      item,
      entry,
      finding: finding,
      phone: phone,
      keyboardVisible: keyboardVisible,
      folders: folders,
    ),
  };

  Widget _pdfRow(
    BuildContext context,
    JournalListItem item,
    RecentPdf pdf, {
    required bool phone,
  }) {
    final used = pdf.lastUsed;
    final strings = MaterialLocalizations.of(context);
    return JournalDocumentRow(
      icon: Icons.picture_as_pdf_outlined,
      name: pdf.name,
      nameTooltip: pdf.path,
      type: 'PDF',
      typeTooltip: 'Recently opened PDF',
      date: used == null ? null : journalRowDate(context, used),
      dateTooltip: used == null
          ? null
          : 'Last opened ${strings.formatMediumDate(used)}',
      selected: _selectedKey == item.key,
      onTap: _changingNotes ? null : () => _tap(item, phone: phone),
    );
  }

  Widget _noteRow(
    BuildContext context,
    JournalListItem item,
    JournalDocumentSearchEntry entry, {
    required bool finding,
    required bool phone,
    required bool keyboardVisible,
    required Map<int, JournalFolder> folders,
  }) {
    final strings = MaterialLocalizations.of(context);
    final note = entry.note;
    final created = entry.created;
    final brief = keyboardVisible;
    return JournalDocumentRow(
      icon: Icons.description_outlined,
      name: entry.displayName,
      nameTooltip: [
        note.originalFilePath ?? entry.displayName,
        if (entry.showNoteTitle) entry.title,
      ].join('\n'),
      type: entry.kindLabel,
      typeTooltip: entry.fileType,
      date: _showTrash || brief
          ? null
          : journalRowDate(context, entry.modified),
      dateTooltip: [
        'Modified ${strings.formatMediumDate(entry.modified)}',
        if (created != null) 'Created ${strings.formatMediumDate(created)}',
      ].join('\n'),
      location: finding && !brief ? _folderPath(note.folderId, folders) : null,
      preview: brief ? '' : _query.preview(entry, locateMatch: finding),
      selected: _selectedKey == item.key,
      openNow: !_showTrash && note.id == _activeNoteId,
      onTap: _showTrash || _changingNotes
          ? null
          : () => _tap(item, phone: phone),
      actions: brief ? const [] : _noteActions(note),
    );
  }

  /// Pin and Trash (or Restore, in the Trash) for a note's row.
  List<Widget> _noteActions(JournalDocument note) {
    final busy = _changingNotes;
    return [
      if (!_showTrash)
        JournalRowAction(
          tooltip: note.pinned ? 'Unpin note' : 'Pin note',
          onPressed: busy ? null : () => _togglePin(note),
          icon: note.pinned ? Icons.push_pin : Icons.push_pin_outlined,
        ),
      JournalRowAction(
        tooltip: _showTrash ? 'Restore note' : 'Move note to Trash',
        onPressed: busy ? null : () => _changeTrash(note),
        icon: _showTrash
            ? Icons.restore_from_trash_outlined
            : Icons.delete_outline,
      ),
    ];
  }

  List<JournalListItem> _items(
    List<JournalDocumentSearchEntry> entries,
    Map<int, JournalFolder> folders,
    List<RecentPdf> recentPdfs,
  ) => journalListItems(
    entries: entries,
    folders: folders.values,
    pdfs: recentPdfs,
    folderId: folderId,
    query: _query,
    date: _date,
    trash: _showTrash,
    moving: widget.moving,
    kind: widget.moving ? JournalDocumentKind.all : _kind,
    sort: _sort,
  );

  Widget _documentList(
    List<JournalListItem> items,
    Map<int, JournalFolder> folders,
    List<RecentPdf> recentPdfs, {
    List<Widget> leading = const [],
    required bool phone,
    required bool keyboardVisible,
  }) {
    final finding = !_showTrash && (!_query.isEmpty || _date != null);
    if (items.isEmpty) {
      final empty = ListTile(
        title: Text(
          _showTrash
              ? 'Trash is empty'
              : finding
              ? (recentPdfs.isEmpty
                    ? 'No matching notes'
                    : 'No matching notes or PDFs')
              : widget.moving
              ? 'No subfolders'
              : _kind == JournalDocumentKind.pdfs
              ? 'No recent PDFs'
              : 'This folder is empty',
        ),
      );
      if (leading.isEmpty) return empty;
      return ListView(children: [...leading, empty]);
    }
    return ListView.builder(
      key: ValueKey((
        _showTrash,
        folderId,
        _searchController.text,
        _date,
        _kind,
        _sort,
      )),
      itemCount: leading.length + items.length,
      itemBuilder: (context, index) => index < leading.length
          ? leading[index]
          : _row(
              context,
              items[index - leading.length],
              finding: finding,
              phone: phone,
              keyboardVisible: keyboardVisible,
              folders: folders,
            ),
    );
  }

  void _folderAction(String action, JournalFolder? folder) {
    switch (action) {
      case 'create':
        _nameFolder();
      case 'rename':
        _nameFolder(folder: folder);
      case 'export':
        _choose(JournalDocumentAction.export);
      case 'viewPdf':
        _choose(JournalDocumentAction.viewPdf);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RecentPdf>>(
    future: widget.recentPdfs,
    builder: (context, snapshot) =>
        _buildDialog(context, snapshot.data ?? const []),
  );

  Widget _buildDialog(
    BuildContext context,
    List<RecentPdf> recentPdfs,
  ) => FutureBuilder(
    future: folders,
    builder: (context, snapshot) {
      final allFolders = snapshot.data ?? const <JournalFolder>[];
      final byId = {for (final folder in allFolders) folder.id: folder};
      final folder = byId[folderId];
      final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
      final size = MediaQuery.sizeOf(context);
      final phone = size.width < 600;
      final compact = keyboardVisible || phone;
      final title = _showTrash
          ? 'Journal Trash'
          : widget.moving
          ? 'Move note'
          : 'Journal documents';
      return Dialog(
        insetPadding: phone
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: 24,
                vertical: keyboardVisible ? 8 : 24,
              ),
        shape: phone ? const RoundedRectangleBorder() : null,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          // Most of the screen on a Mac or iPad; the whole screen on a phone.
          width: phone ? size.width : math.min(size.width * 0.86, 1000),
          height: phone ? size.height : math.min(size.height * 0.86, 860),
          child: SafeArea(
            bottom: !keyboardVisible,
            child: FutureBuilder(
              future: notes,
              builder: (context, noteSnapshot) {
                final entries =
                    noteSnapshot.data ?? const <JournalDocumentSearchEntry>[];
                final loading =
                    !snapshot.hasData ||
                    !noteSnapshot.hasData ||
                    noteSnapshot.connectionState == ConnectionState.waiting;
                final items = loading
                    ? const <JournalListItem>[]
                    : _items(entries, byId, recentPdfs);
                final selected = items
                    .where((item) => item.key == _selectedKey)
                    .firstOrNull;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        keyboardVisible ? 8 : 18,
                        20,
                        keyboardVisible ? 4 : 8,
                      ),
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _body(
                          context,
                          folder: folder,
                          byId: byId,
                          entries: entries,
                          items: items,
                          recentPdfs: recentPdfs,
                          loading: loading,
                          failed: snapshot.hasError || noteSnapshot.hasError,
                          foldersLoaded: snapshot.hasData,
                          phone: phone,
                          keyboardVisible: keyboardVisible,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: compact ? 4 : 10,
                      ),
                      child: _actions(
                        selected: selected,
                        foldersLoaded: snapshot.hasData,
                        compact: compact,
                        phone: phone,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );

  Widget? _errorText(BuildContext context) => switch (_error) {
    final message? => Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
    null => null,
  };

  Widget _header(
    JournalFolder? folder, {
    required bool phone,
    required bool foldersLoaded,
  }) => JournalFolderHeader(
    folder: folder,
    phone: phone,
    moving: widget.moving,
    enabled: !_changingNotes,
    foldersLoaded: foldersLoaded,
    onParent: () => _navigateTo(folder?.parentId),
    onLocations: widget.onLocations,
    onTrash: () => _openTrash(true),
    onAction: (action) => _folderAction(action, folder),
  );

  Widget _searchBar(Set<DateTime> days, List<RecentPdf> recentPdfs) =>
      JournalDocumentSearchBar(
        controller: _searchController,
        enabled: !_changingNotes,
        includesPdfs: recentPdfs.isNotEmpty,
        date: _date,
        onChanged: _setQuery,
        onPickDate: days.isEmpty
            ? null
            : () => _pickDate(days, includesPdfs: recentPdfs.isNotEmpty),
        onClearDate: () => setState(() => _date = null),
      );

  /// Which kinds of document to show, and how to sort them.
  Widget _viewControls(List<RecentPdf> recentPdfs) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 2),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        if (recentPdfs.isNotEmpty)
          JournalKindFilter(
            kind: _kind,
            onChanged: _changingNotes
                ? null
                : (kind) => setState(() {
                    _kind = kind;
                    _selectedKey = null;
                  }),
          ),
        JournalSortMenu(
          sort: _sort,
          onChanged: (sort) => setState(() => _sort = sort),
        ),
      ],
    ),
  );

  Widget _body(
    BuildContext context, {
    required JournalFolder? folder,
    required Map<int, JournalFolder> byId,
    required List<JournalDocumentSearchEntry> entries,
    required List<JournalListItem> items,
    required List<RecentPdf> recentPdfs,
    required bool loading,
    required bool failed,
    required bool foldersLoaded,
    required bool phone,
    required bool keyboardVisible,
  }) {
    final days = journalListDays(loading ? const [] : entries, recentPdfs);
    final header = !_showTrash && (!keyboardVisible || widget.moving)
        ? _header(folder, phone: phone, foldersLoaded: foldersLoaded)
        : null;
    final searching = !_showTrash && !widget.moving;
    final search = searching ? _searchBar(days, recentPdfs) : null;
    final viewControls = searching && !keyboardVisible
        ? _viewControls(recentPdfs)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        // A short window (a phone on its side, or while the keyboard
        // closes) scrolls the folder header and view controls with the
        // list, so the list always keeps room and only search stays put.
        final roomy = constraints.maxHeight >= 380;
        final fixed = [?header, ?viewControls];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (roomy) ?header,
            if (search != null) ...[const SizedBox(height: 4), search],
            if (roomy) ?viewControls,
            ?_errorText(context),
            const SizedBox(height: 4),
            Expanded(
              child: failed
                  ? const Center(child: Text('Could not open Journal folders.'))
                  : loading
                  ? const Center(child: CircularProgressIndicator())
                  : _documentList(
                      items,
                      byId,
                      recentPdfs,
                      leading: roomy ? const [] : fixed,
                      phone: phone,
                      keyboardVisible: keyboardVisible,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _actions({
    required JournalListItem? selected,
    required bool foldersLoaded,
    required bool compact,
    required bool phone,
  }) {
    if (_showTrash) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          onPressed: _changingNotes ? null : () => _openTrash(false),
          child: const Text('Back to documents'),
        ),
      );
    }
    return Row(
      children: [
        if (!widget.moving)
          ...journalFileActions(
            compact: compact,
            enabled: !_changingNotes,
            onOpenFile: () => _choose(JournalDocumentAction.openFile),
            onOpenWordOrPdf: () => _choose(JournalDocumentAction.openWordOrPdf),
          ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.moving ? 'Cancel' : 'Close'),
        ),
        const SizedBox(width: 8),
        if (widget.moving)
          FilledButton(
            onPressed: foldersLoaded && folderId != widget.current?.folderId
                ? () => _choose(JournalDocumentAction.move)
                : null,
            child: const Text('Move here'),
          )
        else ...[
          if (!phone) ...[
            OutlinedButton(
              onPressed: selected == null || _changingNotes
                  ? null
                  : () => _open(selected),
              child: const Text('Open'),
            ),
            const SizedBox(width: 8),
          ],
          FilledButton(
            onPressed: foldersLoaded && !_changingNotes
                ? () => _choose(JournalDocumentAction.create)
                : null,
            child: const Text('New note'),
          ),
        ],
      ],
    );
  }
}
