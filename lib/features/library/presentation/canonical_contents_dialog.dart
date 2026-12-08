import 'package:flutter/material.dart';
import '../data/library_document_repository.dart';

/// Reading order is independent of the authored menu tree. Illustration
/// indexes may link backwards or to the same page as a chapter heading.
List<LibraryCanonicalNavigationDestination> canonicalReadingSequence(
  List<LibraryCanonicalNavigationDestination> entries,
) {
  final byBlock = <String, LibraryCanonicalNavigationDestination>{};
  for (final entry in entries.where((entry) => entry.inReadingSequence)) {
    final prior = byBlock[entry.block.id];
    if (prior == null || entry.isChapter || entry.depth > prior.depth) {
      byBlock[entry.block.id] = entry;
    }
  }
  return byBlock.values.toList()
    ..sort((a, b) => a.block.displayOrder.compareTo(b.block.displayOrder));
}

class CanonicalContentsDialog extends StatelessWidget {
  const CanonicalContentsDialog({
    super.key,
    required this.entries,
    required this.currentId,
    required this.onSelected,
    this.onCoverSelected,
    this.openChaptersFirst = false,
  });
  final List<LibraryCanonicalNavigationDestination> entries;
  final String? currentId;
  final bool openChaptersFirst;
  final VoidCallback? onCoverSelected;
  final ValueChanged<LibraryCanonicalNavigationDestination> onSelected;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final entry in entries) entry.id: entry};
    final children = <String?, List<LibraryCanonicalNavigationDestination>>{};
    // Reject cycles as hierarchy edges; keep every destination reachable.
    String? parentOf(LibraryCanonicalNavigationDestination entry) {
      var parent = entry.parentId;
      final seen = {entry.id};
      while (parent != null) {
        if (!seen.add(parent)) return null;
        final ancestor = byId[parent];
        if (ancestor == null) return null;
        parent = ancestor.parentId;
      }
      return entry.parentId;
    }

    for (final entry in entries) {
      (children[parentOf(entry)] ??= []).add(entry);
    }
    final expanded = <String>{};
    final chapterGroup = openChaptersFirst
        ? (children[null] ?? const [])
              .where((entry) => entry.label.trim() == 'Chapters')
              .firstOrNull
        : null;
    if (chapterGroup != null) {
      expanded.add(chapterGroup.id);
    } else {
      var parent = byId[currentId]?.parentId;
      while (parent != null && expanded.add(parent)) {
        parent = byId[parent]?.parentId;
      }
    }
    final theme = Theme.of(context);
    Widget row(LibraryCanonicalNavigationDestination entry) {
      final selected = entry.id == currentId;
      final nested = children[entry.id] ?? const [];
      final label = Text(
        entry.label,
        style: TextStyle(
          fontWeight: selected || nested.isNotEmpty ? FontWeight.w600 : null,
          color: selected ? theme.colorScheme.primary : null,
        ),
      );
      if (nested.isEmpty) {
        return ListTile(
          key: ValueKey('contents:${entry.id}'),
          selected: selected,
          selectedTileColor: theme.colorScheme.primary.withValues(alpha: .12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          title: label,
          onTap: () => onSelected(entry),
        );
      }
      return ExpansionTile(
        key: openChaptersFirst
            ? ValueKey('contents:${entry.id}')
            : PageStorageKey('contents:${entry.id}'),
        initiallyExpanded: expanded.contains(entry.id),
        controlAffinity: ListTileControlAffinity.leading,
        tilePadding: const EdgeInsets.symmetric(horizontal: 8),
        childrenPadding: const EdgeInsets.only(left: 18),
        shape: const Border(),
        collapsedShape: const Border(),
        title: label,
        trailing: IconButton(
          tooltip: 'Open ${entry.label}',
          icon: const Icon(Icons.arrow_forward, size: 20),
          onPressed: () => onSelected(entry),
        ),
        children: nested.map(row).toList(growable: false),
      );
    }

    return AlertDialog(
      title: const Text('Contents'),
      content: SizedBox(
        width: 480,
        child: ListView(
          shrinkWrap: true,
          children: [
            if (onCoverSelected != null)
              ListTile(
                leading: const Icon(Icons.book),
                title: const Text('Cover'),
                onTap: onCoverSelected,
              ),
            ...(children[null] ?? const []).map(row),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
