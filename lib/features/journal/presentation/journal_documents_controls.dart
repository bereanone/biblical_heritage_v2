import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/journal_repository.dart';
import 'journal_document_rows.dart';

/// The search field, date finder and active date chip at the top of the
/// documents window.
class JournalDocumentSearchBar extends StatelessWidget {
  const JournalDocumentSearchBar({
    super.key,
    required this.controller,
    required this.enabled,
    required this.includesPdfs,
    required this.date,
    required this.onChanged,
    required this.onPickDate,
    required this.onClearDate,
  });

  final TextEditingController controller;
  final bool enabled, includesPdfs;
  final DateTime? date;
  final ValueChanged<String> onChanged;
  final VoidCallback? onPickDate;
  final VoidCallback onClearDate;

  @override
  Widget build(BuildContext context) {
    final date = this.date;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: enabled,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                decoration: InputDecoration(
                  labelText: includesPdfs
                      ? 'Search notes and PDFs'
                      : 'Search all notes',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: controller.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            controller.clear();
                            onChanged('');
                          },
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Find by date',
              onPressed: enabled ? onPickDate : null,
              icon: const Icon(Icons.calendar_today_outlined),
            ),
          ],
        ),
        if (date != null)
          InputChip(
            label: Text(
              MaterialLocalizations.of(context).formatShortDate(date),
            ),
            deleteButtonTooltipMessage: 'Clear date filter',
            onDeleted: enabled ? onClearDate : null,
          ),
      ],
    );
  }
}

/// Folder name with labeled Locations, Trash and More buttons. On a phone
/// the buttons sit on their own line so the folder name keeps its room.
class JournalFolderHeader extends StatelessWidget {
  const JournalFolderHeader({
    super.key,
    required this.folder,
    required this.phone,
    required this.moving,
    required this.enabled,
    required this.foldersLoaded,
    required this.onParent,
    required this.onLocations,
    required this.onTrash,
    required this.onAction,
  });

  final JournalFolder? folder;
  final bool phone, moving, enabled, foldersLoaded;
  final VoidCallback onParent, onTrash;
  final Future<void> Function() onLocations;

  /// Called with 'create', 'rename', 'export' or 'viewPdf'.
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final folder = this.folder;
    final name = Row(
      children: [
        if (folder != null)
          IconButton(
            tooltip: 'Parent folder',
            onPressed: onParent,
            icon: const Icon(Icons.arrow_upward),
          ),
        Expanded(
          child: Text(
            folder?.name ?? 'Journal',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ],
    );
    final buttons = <Widget>[
      if (!moving) ...[
        TextButton.icon(
          onPressed: enabled ? onLocations : null,
          icon: const Icon(Icons.settings_outlined, size: 18),
          label: const Text('Locations'),
        ),
        TextButton.icon(
          onPressed: enabled ? onTrash : null,
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text('Trash'),
        ),
      ],
      if (foldersLoaded) _moreMenu(),
    ];
    if (!phone) {
      return Row(
        children: [
          Expanded(child: name),
          ...buttons,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        name,
        Wrap(spacing: 4, children: buttons),
      ],
    );
  }

  Widget _moreMenu() => PopupMenuButton<String>(
    tooltip: 'Folder actions',
    onSelected: onAction,
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'create', child: Text('New folder')),
      if (folder != null)
        const PopupMenuItem(value: 'rename', child: Text('Rename folder')),
      if (!moving)
        PopupMenuItem(
          value: 'export',
          child: Text(folder == null ? 'Export Journal' : 'Export folder'),
        ),
      if (!moving &&
          !kIsWeb &&
          [
            TargetPlatform.macOS,
            TargetPlatform.iOS,
            TargetPlatform.android,
          ].contains(defaultTargetPlatform))
        const PopupMenuItem(
          value: 'viewPdf',
          child: Text('View Original PDF…'),
        ),
    ],
    child: const JournalMenuLabel(icon: Icons.more_horiz, label: 'More'),
  );
}

/// The Open from Files button. iPhone, iPad and Android also offer the Word,
/// RTF, text, HTML & PDF importer from the same menu.
List<Widget> journalFileActions({
  required bool compact,
  required bool enabled,
  required VoidCallback onOpenFile,
  required VoidCallback onOpenWordOrPdf,
}) {
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);
  if (mobile) {
    return [
      PopupMenuButton<bool>(
        tooltip: 'Open file options',
        enabled: enabled,
        onSelected: (wordOrPdf) => wordOrPdf ? onOpenWordOrPdf() : onOpenFile(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: false, child: Text('Open from Files…')),
          PopupMenuItem(
            value: true,
            child: Text('Word, RTF, Text, HTML & PDF…'),
          ),
        ],
        icon: compact ? const Icon(Icons.folder_open) : null,
        child: compact
            ? null
            : const JournalMenuLabel(
                icon: Icons.folder_open,
                label: 'Open from Files…',
              ),
      ),
    ];
  }
  final open = enabled ? onOpenFile : null;
  return [
    if (compact)
      IconButton(
        tooltip: 'Open from Files…',
        onPressed: open,
        icon: const Icon(Icons.folder_open),
      )
    else
      TextButton.icon(
        onPressed: open,
        icon: const Icon(Icons.folder_open),
        label: const Text('Open from Files…'),
      ),
  ];
}
