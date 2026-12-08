import 'package:flutter/material.dart';

const _sourceNames = ['Bible', 'eLibrary', 'Quarterly', 'Dictionary'];

class JournalSourceTabs extends StatelessWidget {
  const JournalSourceTabs({
    super.key,
    required this.selected,
    required this.showingPromise,
    required this.onSelected,
  });

  final int selected;
  final bool showingPromise;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (index, name) in _sourceNames.indexed)
              Padding(
                padding: const EdgeInsets.all(4),
                child: ChoiceChip(
                  label: Text(index == 2 && showingPromise ? 'Promise' : name),
                  labelStyle: TextStyle(color: colors.onSurface),
                  checkmarkColor: colors.onSurface,
                  backgroundColor: colors.surfaceContainerHigh,
                  selectedColor: Color.alphaBlend(
                    colors.onSurface.withValues(alpha: .16),
                    colors.surface,
                  ),
                  selected: selected == index,
                  onSelected: (_) => onSelected(index),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

PreferredSizeWidget journalLessonReadingAppBar({
  required VoidCallback onWrite,
  required ValueChanged<int> onSourceSelected,
}) => AppBar(
  title: const Text('Sabbath School'),
  actions: [
    IconButton(
      tooltip: 'Write in Journal',
      onPressed: onWrite,
      icon: const Icon(Icons.edit_note),
    ),
    PopupMenuButton<int>(
      tooltip: 'Study sources',
      icon: const Icon(Icons.menu_book_outlined),
      onSelected: onSourceSelected,
      itemBuilder: (_) => [
        for (final (index, name) in _sourceNames.indexed)
          if (index != 2) PopupMenuItem(value: index, child: Text(name)),
      ],
    ),
  ],
);
