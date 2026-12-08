part of 'library_screen.dart';

class _LibraryPane extends StatelessWidget {
  const _LibraryPane({
    super.key,
    required this.books,
    required this.selectedBookId,
    required this.view,
    required this.coverSize,
    required this.onSelectBook,
    this.onLongPressBook,
    required this.isEmptyMessage,
  });

  final List<LibraryCatalogItem> books;
  final String? selectedBookId;
  final _LibraryView view;
  final _LibraryCoverSize coverSize;
  final ValueChanged<LibraryCatalogItem> onSelectBook;
  final ValueChanged<LibraryCatalogItem>? onLongPressBook;
  final String isEmptyMessage;

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) {
      return Center(
        child: Text(
          isEmptyMessage,
          textAlign: TextAlign.center,
          style: libraryBodyTextStyle(
            context,
            Theme.of(context).textTheme.bodyLarge,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );
    }

    return switch (view) {
      _LibraryView.shelf => LayoutBuilder(
        builder: (context, constraints) {
          const spacing = 12.0;
          int columns(_LibraryCoverSize size) => math.max(
            1,
            (constraints.maxWidth / (size.targetWidth + spacing)).ceil(),
          );
          final mediumColumns = columns(_LibraryCoverSize.medium);
          final count = switch (coverSize) {
            _LibraryCoverSize.small => math.max(
              columns(coverSize),
              mediumColumns + 1,
            ),
            _LibraryCoverSize.medium => mediumColumns,
            _LibraryCoverSize.large => math.max(
              1,
              math.min(columns(coverSize), mediumColumns - 1),
            ),
          };
          return GridView.builder(
            key: const PageStorageKey('library-shelf'),
            padding: const EdgeInsets.only(bottom: 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: count,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              childAspectRatio: 0.73,
            ),
            itemCount: books.length,
            itemBuilder: (context, index) {
              final item = books[index];
              return _BookCoverCard(
                item: item,
                selected: item.id == selectedBookId,
                onTap: () => onSelectBook(item),
                onLongPress: onLongPressBook == null
                    ? null
                    : () => onLongPressBook!(item),
              );
            },
          );
        },
      ),
      _LibraryView.list => ListView.separated(
        key: const PageStorageKey('library-list'),
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: books.length,
        separatorBuilder: (context, index) => const SizedBox(height: 2),
        itemBuilder: (context, index) {
          final item = books[index];
          return _BookListTile(
            item: item,
            selected: item.id == selectedBookId,
            onTap: () => onSelectBook(item),
            onLongPress: onLongPressBook == null
                ? null
                : () => onLongPressBook!(item),
          );
        },
      ),
    };
  }
}

class _RecentPane extends StatelessWidget {
  const _RecentPane({
    super.key,
    required this.books,
    required this.selectedBookId,
    required this.onSelectBook,
    this.onLongPressBook,
    required this.isEmptyMessage,
  });

  final List<LibraryCatalogItem> books;
  final String? selectedBookId;
  final ValueChanged<LibraryCatalogItem> onSelectBook;
  final ValueChanged<LibraryCatalogItem>? onLongPressBook;
  final String isEmptyMessage;

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) {
      return Center(
        child: Text(
          isEmptyMessage,
          textAlign: TextAlign.center,
          style: libraryBodyTextStyle(
            context,
            Theme.of(context).textTheme.bodyLarge,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: books.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) {
        final item = books[index];
        return _BookListTile(
          item: item,
          selected: item.id == selectedBookId,
          onTap: () => onSelectBook(item),
          onLongPress: onLongPressBook == null
              ? null
              : () => onLongPressBook!(item),
          trailing: _RecentStamp(item: item),
        );
      },
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onApply,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onApply;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final hasText = value.text.isNotEmpty;
        return DictationTextField(
          dictationLabel: 'Dictate book search',
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          textInputAction: TextInputAction.search,
          style: libraryBodyTextStyle(
            context,
            theme.textTheme.bodyMedium,
            color: theme.colorScheme.onSurface,
          ),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Find book/title',
            hintStyle: libraryCaptionTextStyle(
              context,
              theme.textTheme.bodySmall,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            suffixIcon: hasText
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Apply search',
                        icon: const Icon(Icons.search),
                        onPressed: onApply,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: onClear,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                      ),
                    ],
                  )
                : null,
            suffixIconConstraints: const BoxConstraints(
              minWidth: 0,
              minHeight: 0,
            ),
            filled: true,
            fillColor: _librarySurfaceHighestColor(theme),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: _libraryOutlineColor(theme)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: _libraryOutlineColor(theme)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: theme.colorScheme.primary,
                width: 1.5,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            labelStyle: libraryControlTextStyle(
              context,
              theme.textTheme.bodyMedium,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }
}

class _CollectionFilterMenu extends StatelessWidget {
  const _CollectionFilterMenu({
    required this.currentValue,
    required this.options,
    required this.onSelected,
  });

  final String currentValue;
  final List<LibraryCollectionFilterOption> options;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = options.where((option) => option.value == currentValue);
    // Popup menus remain open when dismissing the search keyboard changes
    // the responsive toolbar layout and disposes the original button.
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final button = context.findRenderObject()! as RenderBox;
        final overlay =
            Navigator.of(context).overlay!.context.findRenderObject()!
                as RenderBox;
        final position = RelativeRect.fromRect(
          Rect.fromPoints(
            button.localToGlobal(Offset.zero, ancestor: overlay),
            button.localToGlobal(
              button.size.bottomRight(Offset.zero),
              ancestor: overlay,
            ),
          ),
          Offset.zero & overlay.size,
        );
        // Capture the parent's callback: the toolbar may be rebuilt while
        // this independent route is open, but selection must still apply.
        final select = onSelected;
        final value = await showMenu<String>(
          context: context,
          position: position,
          initialValue: currentValue,
          color: _librarySurfaceHighColor(theme),
          items: [
            for (final option in options)
              PopupMenuItem<String>(
                value: option.value,
                child: Text(option.label),
              ),
          ],
        );
        if (value != null) select(value);
      },
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: _librarySurfaceHighColor(theme),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _libraryOutlineColor(theme)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.folder_outlined,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                selected.isEmpty ? 'All Collections' : selected.first.label,
                overflow: TextOverflow.ellipsis,
                style: libraryControlTextStyle(
                  context,
                  theme.textTheme.labelLarge,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _FileTypeFilterMenu extends StatelessWidget {
  const _FileTypeFilterMenu({
    required this.currentValue,
    required this.onSelected,
  });

  final String currentValue;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final label = switch (currentValue.trim().toLowerCase()) {
      'pdfs' => 'PDFs',
      'all' => 'File Type',
      _ => 'ePubs',
    };
    return _FilterMenuButton(
      tooltip: 'Choose file type',
      icon: Icons.filter_alt_outlined,
      label: label,
      onSelected: onSelected,
      currentValue: currentValue,
      items: const [
        PopupMenuItem<String>(value: 'ePubs', child: Text('ePubs')),
        PopupMenuItem<String>(value: 'PDFs', child: Text('PDFs')),
        PopupMenuItem<String>(value: 'all', child: Text('All')),
      ],
    );
  }
}

class _FilterMenuButton extends StatelessWidget {
  const _FilterMenuButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onSelected,
    required this.currentValue,
    required this.items,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final ValueChanged<String> onSelected;
  final String currentValue;
  final List<PopupMenuEntry<String>> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: tooltip,
      onSelected: onSelected,
      initialValue: currentValue,
      itemBuilder: (context) => items,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _librarySurfaceHighColor(Theme.of(context)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _libraryOutlineColor(Theme.of(context))),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: libraryControlTextStyle(
                context,
                Theme.of(context).textTheme.labelLarge,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverSizeMenu extends StatelessWidget {
  const _CoverSizeMenu({
    required this.size,
    required this.onSelected,
    this.iconOnly = false,
  });

  final _LibraryCoverSize size;
  final ValueChanged<_LibraryCoverSize> onSelected;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    const icon = Icons.photo_size_select_large_outlined;
    List<PopupMenuEntry<_LibraryCoverSize>> options(BuildContext context) => [
      for (final option in _LibraryCoverSize.values)
        CheckedPopupMenuItem(
          value: option,
          checked: option == size,
          child: Text(option.label),
        ),
    ];

    if (iconOnly) {
      return PopupMenuButton<_LibraryCoverSize>(
        tooltip: 'Cover size',
        icon: const Icon(icon),
        onSelected: onSelected,
        itemBuilder: options,
      );
    }

    final theme = Theme.of(context);
    return PopupMenuButton<_LibraryCoverSize>(
      tooltip: 'Cover size',
      onSelected: onSelected,
      itemBuilder: options,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: _librarySurfaceHighColor(theme),
          border: Border.all(color: _libraryOutlineColor(theme)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              size.label,
              style: libraryControlTextStyle(
                context,
                theme.textTheme.labelLarge,
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

class _SearchTextButton extends StatelessWidget {
  const _SearchTextButton({required this.onPressed, this.iconOnly = false});

  final VoidCallback onPressed;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? 12 : 14),
          decoration: BoxDecoration(
            color: _librarySurfaceHighColor(theme),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.manage_search_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              if (!iconOnly) ...[
                const SizedBox(width: 6),
                Text(
                  'Search Text',
                  style: libraryControlTextStyle(
                    context,
                    theme.textTheme.labelLarge,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return iconOnly ? Tooltip(message: 'Search Text', child: button) : button;
  }
}

class _TabSelector extends StatelessWidget {
  const _TabSelector({required this.selectedTab, required this.onChanged});

  final _LibraryTab selectedTab;
  final ValueChanged<_LibraryTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<_LibraryTab>(
      style: _librarySegmentedButtonStyle(context),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: _LibraryTab.topShelf,
          label: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Top Shelf', maxLines: 1, softWrap: false),
          ),
        ),
        ButtonSegment(
          value: _LibraryTab.books,
          label: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('All Books', maxLines: 1, softWrap: false),
          ),
        ),
        ButtonSegment(
          value: _LibraryTab.recent,
          label: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Recent', maxLines: 1, softWrap: false),
          ),
        ),
      ],
      selected: {selectedTab},
      onSelectionChanged: (selection) {
        if (selection.isEmpty) return;
        onChanged(selection.first);
      },
    );
  }
}

class _ViewToggleRow extends StatelessWidget {
  const _ViewToggleRow({required this.view, required this.onViewChanged});

  final _LibraryView view;
  final ValueChanged<_LibraryView> onViewChanged;

  @override
  Widget build(BuildContext context) {
    // No outer Align: this widget is used both inside a start-aligned
    // Column (large layout) and inside a Wrap (compact sticky toolbar),
    // and Wrap gives children unbounded constraints that a bare Align
    // cannot resolve without a width/height factor.
    return SegmentedButton<_LibraryView>(
      style: _librarySegmentedButtonStyle(context),
      segments: [
        ButtonSegment(
          value: _LibraryView.shelf,
          icon: Icon(Icons.grid_view_rounded),
          label: const Text('Shelf'),
        ),
        ButtonSegment(
          value: _LibraryView.list,
          icon: Icon(Icons.view_list_rounded),
          label: const Text('List'),
        ),
      ],
      selected: {view},
      onSelectionChanged: (selection) {
        if (selection.isEmpty) return;
        onViewChanged(selection.first);
      },
    );
  }
}

ButtonStyle _librarySegmentedButtonStyle(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final selectedForeground = scheme.onPrimaryContainer;
  final unselectedForeground = scheme.onSurfaceVariant;

  return ButtonStyle(
    visualDensity: VisualDensity.compact,
    padding: WidgetStateProperty.all(
      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    ),
    side: WidgetStateProperty.all(BorderSide(color: scheme.outlineVariant)),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      return states.contains(WidgetState.selected)
          ? scheme.primaryContainer
          : scheme.surfaceContainerHigh;
    }),
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      return states.contains(WidgetState.selected)
          ? selectedForeground
          : unselectedForeground;
    }),
    iconColor: WidgetStateProperty.resolveWith((states) {
      return states.contains(WidgetState.selected)
          ? selectedForeground
          : unselectedForeground;
    }),
    textStyle: WidgetStateProperty.all(
      theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}

// Renders the A-Z filter as a single horizontally scrollable row rather than
// a multi-line Wrap, so it never grows to consume several rows of vertical
// space on short or narrow layouts. Also honors vertical mouse-wheel input
// (redirected to horizontal scroll) for desktop/trackpad usability.
class _AlphabetStrip extends StatefulWidget {
  const _AlphabetStrip({
    required this.selectedInitialLetter,
    required this.availableInitialLetters,
    required this.onChanged,
  });

  final String? selectedInitialLetter;
  final List<String> availableInitialLetters;
  final ValueChanged<String?> onChanged;

  @override
  State<_AlphabetStrip> createState() => _AlphabetStripState();
}

class _AlphabetStripState extends State<_AlphabetStrip> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    final delta = event.scrollDelta.dy.abs() > event.scrollDelta.dx.abs()
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (delta == 0) return;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _scrollController.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.availableInitialLetters.isEmpty) {
      return const SizedBox.shrink();
    }

    // A visible, draggable Scrollbar is the affordance that lets a desktop
    // user reach letters past the visible edge — relying on trackpad swipe
    // or the wheel-redirect above alone leaves no discoverable way to tell
    // there's more to scroll to, or a fallback if a given input device
    // doesn't trigger a horizontal drag/scroll gesture.
    return SizedBox(
      key: const ValueKey('library-alphabet-strip'),
      height: 52,
      child: Listener(
        onPointerSignal: _handlePointerSignal,
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          trackVisibility: true,
          child: ListView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            children: [
              _LetterChip(
                label: 'All',
                selected: widget.selectedInitialLetter == null,
                onPressed: () => widget.onChanged(null),
              ),
              for (final letter in widget.availableInitialLetters) ...[
                const SizedBox(width: 6),
                _LetterChip(
                  label: letter,
                  selected: widget.selectedInitialLetter == letter,
                  onPressed: () => widget.onChanged(letter),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LetterChip extends StatelessWidget {
  const _LetterChip({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onPressed(),
      selectedColor: _librarySelectedColor(Theme.of(context)),
      backgroundColor: _librarySurfaceHighestColor(Theme.of(context)),
      labelStyle: libraryControlTextStyle(
        context,
        Theme.of(context).textTheme.labelLarge,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurface,
      ),
      side: BorderSide(color: _libraryOutlineColor(Theme.of(context))),
      shape: StadiumBorder(
        side: BorderSide(color: _libraryOutlineColor(Theme.of(context))),
      ),
    );
  }
}

Widget _bookCoverFrame({
  required BuildContext context,
  required String title,
  required String subtitle,
  required BorderRadius borderRadius,
  required bool compact,
  required bool showCaption,
}) {
  final theme = Theme.of(context);
  final fillColor = _libraryFallbackCoverColor(theme);
  final accentColor = _placeholderAccentColor(title);
  final fontScale = libraryFontScaleOf(context);
  final titleStyle = libraryScaledTextStyle(
    compact ? theme.textTheme.labelMedium : theme.textTheme.titleSmall,
    libraryTitleScale(fontScale),
    fontWeight: FontWeight.w800,
    color: theme.colorScheme.onSurface,
    height: 1.05,
  );
  final subtitleStyle = libraryScaledTextStyle(
    compact ? theme.textTheme.labelSmall : theme.textTheme.bodySmall,
    libraryCaptionScale(fontScale),
    color: theme.colorScheme.onSurfaceVariant,
  );
  final captionInsets = EdgeInsets.symmetric(
    horizontal: compact ? 6 : 8,
    vertical: compact ? 4 : 6,
  );
  final captionSide = compact ? 6.0 : 10.0;
  final captionBottom = compact ? 6.0 : 10.0;

  return ClipRRect(
    borderRadius: borderRadius,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(fillColor, accentColor, compact ? 0.08 : 0.12)!,
            Color.lerp(fillColor, accentColor, compact ? 0.22 : 0.18)!,
          ],
        ),
        border: Border.all(
          color: _libraryOutlineColor(theme).withValues(alpha: 0.75),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.15, -0.25),
                  radius: 1.05,
                  colors: [
                    theme.colorScheme.surface.withValues(
                      alpha: theme.brightness == Brightness.dark ? 0.18 : 0.28,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: compact ? 5 : 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: accentColor.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.28 : 0.20,
                ),
              ),
            ),
          ),
          Positioned(
            right: compact ? 5 : 7,
            top: compact ? 5 : 7,
            bottom: compact ? 5 : 7,
            width: compact ? 1.5 : 2.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (!showCaption)
            _FallbackBookCoverContent(
              title: title,
              author: subtitle,
              compact: compact,
              titleStyle: titleStyle,
              authorStyle: subtitleStyle,
            ),
          if (showCaption)
            Positioned(
              left: captionSide,
              right: captionSide,
              bottom: captionBottom,
              child: Container(
                padding: captionInsets,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.82 : 0.92,
                  ),
                  borderRadius: BorderRadius.circular(compact ? 10 : 12),
                  border: Border.all(color: _libraryOutlineColor(theme)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: subtitleStyle,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _FallbackBookCoverContent extends StatelessWidget {
  const _FallbackBookCoverContent({
    required this.title,
    required this.author,
    required this.compact,
    required this.titleStyle,
    required this.authorStyle,
  });

  final String title;
  final String author;
  final bool compact;
  final TextStyle titleStyle;
  final TextStyle authorStyle;

  @override
  Widget build(BuildContext context) {
    final horizontalPadding = compact ? 8.0 : 14.0;
    final verticalPadding = compact ? 8.0 : 14.0;
    final cleanTitle = normalizeBookDisplayTitle(title);
    final cleanAuthor = normalizeBookDisplayAuthor(author);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding + (compact ? 2 : 4),
        verticalPadding,
        horizontalPadding,
        verticalPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _BoundedCoverText(
              text: cleanTitle,
              style: titleStyle,
              minFontSize: compact ? 8 : 10,
              maxFontSize: compact ? 14 : 18,
              maxLines: 6,
              alignment: Alignment.center,
            ),
          ),
          SizedBox(height: compact ? 4 : 8),
          _BoundedCoverText(
            key: const ValueKey('library-fallback-cover-author'),
            text: cleanAuthor,
            style: authorStyle.copyWith(fontWeight: FontWeight.w600),
            minFontSize: compact ? 7 : 9,
            maxFontSize: compact ? 10 : 12,
            maxLines: 2,
            alignment: Alignment.bottomCenter,
          ),
        ],
      ),
    );
  }
}

class _BoundedCoverText extends StatelessWidget {
  const _BoundedCoverText({
    super.key,
    required this.text,
    required this.style,
    required this.minFontSize,
    required this.maxFontSize,
    required this.maxLines,
    required this.alignment,
  });

  final String text;
  final TextStyle style;
  final double minFontSize;
  final double maxFontSize;
  final int maxLines;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var fontSize = maxFontSize;
        while (fontSize > minFontSize) {
          final painter = TextPainter(
            text: TextSpan(
              text: text,
              style: style.copyWith(fontSize: fontSize, height: 1.08),
            ),
            textAlign: TextAlign.center,
            textDirection: Directionality.of(context),
            maxLines: maxLines,
          )..layout(maxWidth: constraints.maxWidth);
          if (!painter.didExceedMaxLines &&
              painter.height <= constraints.maxHeight) {
            break;
          }
          fontSize -= 0.5;
        }
        return Align(
          alignment: alignment,
          child: Text(
            text,
            textAlign: TextAlign.center,
            softWrap: true,
            maxLines: maxLines,
            overflow: TextOverflow.clip,
            style: style.copyWith(fontSize: fontSize, height: 1.08),
          ),
        );
      },
    );
  }
}

class _BookCoverCard extends StatelessWidget {
  const _BookCoverCard({
    required this.item,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final LibraryCatalogItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = item.displayTitle;
    final subtitle = [
      item.displayAuthor,
      if (item.editionLabel != null) item.editionLabel!,
    ].join(' · ');
    final textColor = theme.colorScheme.onSurface;
    final subduedColor = theme.colorScheme.onSurfaceVariant;

    return Material(
      color: selected
          ? _librarySelectedColor(theme)
          : _librarySurfaceLowColor(theme),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _BookThumbnail(
                  item: item,
                  borderRadius: BorderRadius.circular(14),
                  compact: false,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: libraryControlTextStyle(
                  context,
                  Theme.of(context).textTheme.bodyMedium,
                  fontWeight: FontWeight.w800,
                  color: textColor,
                ),
              ),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: libraryCaptionTextStyle(
                  context,
                  Theme.of(context).textTheme.bodySmall,
                  color: subduedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _placeholderAccentColor(String title) {
  const palette = <Color>[
    Color(0xFF8F6F4E),
    Color(0xFF6F8A65),
    Color(0xFF8A6B5E),
    Color(0xFF76896F),
    Color(0xFF8A7A4F),
    Color(0xFF7B6A58),
  ];
  final normalized = title.trim();
  final index = normalized.hashCode.abs() % palette.length;
  return palette[index];
}

class _BookListTile extends StatelessWidget {
  const _BookListTile({
    required this.item,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.trailing,
  });

  final LibraryCatalogItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textColor = theme.colorScheme.onSurface;
    final subduedColor = theme.colorScheme.onSurfaceVariant;
    return Material(
      color: selected
          ? _librarySelectedColor(theme)
          : _librarySurfaceLowColor(theme),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                _MiniCover(item: item),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: libraryControlTextStyle(
                          context,
                          theme.textTheme.titleSmall,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          item.displayAuthor,
                          if (item.editionLabel != null) item.editionLabel!,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: libraryCaptionTextStyle(
                          context,
                          theme.textTheme.bodySmall,
                          color: subduedColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniCover extends StatelessWidget {
  const _MiniCover({required this.item});

  final LibraryCatalogItem item;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 34,
      height: 46,
      child: _BookThumbnail(
        item: item,
        borderRadius: BorderRadius.circular(10),
        compact: true,
      ),
    );
  }
}

class _RecentStamp extends StatelessWidget {
  const _RecentStamp({required this.item});

  final LibraryCatalogItem item;

  @override
  Widget build(BuildContext context) {
    final stamp = item.lastOpened;
    if (stamp == null) return const SizedBox.shrink();
    return Text(
      _stamp(stamp),
      style: libraryCaptionTextStyle(
        context,
        Theme.of(context).textTheme.bodySmall,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _BookThumbnail extends StatelessWidget {
  const _BookThumbnail({
    required this.item,
    required this.borderRadius,
    required this.compact,
  });

  final LibraryCatalogItem item;
  final BorderRadius borderRadius;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final coverPath = item.coverPath?.trim() ?? '';
    if (coverPath.isNotEmpty) {
      return ClipRRect(
        key: ValueKey('library-artwork-cover-${item.id}'),
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_isLibraryAssetCoverPath(coverPath))
              Image.asset(
                coverPath,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    _fallbackThumbnail(context),
              )
            else
              Image.file(
                File(coverPath),
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    _fallbackThumbnail(context),
              ),
          ],
        ),
      );
    }

    return _fallbackThumbnail(context);
  }

  Widget _fallbackThumbnail(BuildContext context) {
    if (item.collectionGroupKey == 'adventist_pioneer_library') {
      return ClipRRect(
        key: ValueKey('library-leather-fallback-cover-${item.id}'),
        borderRadius: borderRadius,
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = constraints.maxWidth;
                // Reuse the approved template without writing or importing data.
                // Match the title/author areas of the import-time cover generator.
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      PioneerCoverGeneratorService.templateAssetKey,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          _plainFallbackThumbnail(context),
                    ),
                    Positioned(
                      left: side * .13,
                      top: side * .22,
                      width: side * .74,
                      height: side * .42,
                      child: _BoundedCoverText(
                        text: item.displayTitle,
                        style: const TextStyle(
                          fontFamily: 'PlayfairDisplay',
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFF4E0B0),
                        ),
                        minFontSize: side * .022,
                        maxFontSize: side * .088,
                        maxLines: 6,
                        alignment: Alignment.center,
                      ),
                    ),
                    Positioned(
                      left: side * .18,
                      top: side * .75,
                      width: side * .64,
                      height: side * .08,
                      child: _BoundedCoverText(
                        text: item.displayAuthor,
                        style: const TextStyle(
                          fontFamily: 'PlayfairDisplay',
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFE6D2A0),
                        ),
                        minFontSize: side * .016,
                        maxFontSize: side * .032,
                        maxLines: 2,
                        alignment: Alignment.center,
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
    return _plainFallbackThumbnail(context);
  }

  Widget _plainFallbackThumbnail(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey('library-metadata-fallback-cover-${item.id}'),
      child: _bookCoverFrame(
        context: context,
        title: item.displayTitle,
        subtitle: item.displayAuthor,
        borderRadius: borderRadius,
        compact: compact,
        showCaption: false,
      ),
    );
  }
}

@visibleForTesting
Widget buildLibraryShelfCoverForTesting({
  required LibraryCatalogItem item,
  bool compact = false,
}) {
  return _BookThumbnail(
    item: item,
    borderRadius: BorderRadius.circular(14),
    compact: compact,
  );
}

bool _isLibraryAssetCoverPath(String path) {
  return path.trim().replaceAll('\\', '/').startsWith('assets/');
}
