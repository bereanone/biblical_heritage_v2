part of 'library_screen.dart';

class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({
    required this.selection,
    required this.captureImportReport,
    required this.captureImportLoading,
    required this.onOpenBible,
    required this.onOpenLibraryRootSetup,
    required this.onOpenELibrarySetup,
    required this.onOpenCaptureImports,
  });

  final LibraryRootSelection? selection;
  final PioneerCapturedHtmlAvailableImportReport? captureImportReport;
  final bool captureImportLoading;
  final VoidCallback onOpenBible;
  final VoidCallback onOpenLibraryRootSetup;
  final VoidCallback onOpenELibrarySetup;
  final VoidCallback onOpenCaptureImports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fontScale = libraryFontScaleOf(context);
    final bibleButton = FilledButton.tonalIcon(
      onPressed: onOpenBible,
      icon: const Icon(Icons.arrow_back),
      label: Text(
        'Bible',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: libraryControlTextStyle(
          context,
          theme.textTheme.labelLarge,
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      style: _libraryTonalButtonStyle(context),
    );

    final captureImportButton = _CaptureImportButton(
      availableCount: captureImportReport?.availableCount ?? 0,
      loading: captureImportLoading,
      onPressed: onOpenCaptureImports,
    );
    final showCaptureImportButton =
        !captureImportLoading && (captureImportReport?.availableCount ?? 0) > 0;
    final journalButton = IconButton(
      tooltip: 'Journal',
      onPressed: () => JournalScreen.open(context),
      icon: const Icon(Icons.edit_note),
    );

    final actionsMenu = _LibraryActionsMenu(
      needsReconnect:
          selection?.needsReconnect == true ||
          selection?.isExplicitlySelected == false,
      onSelected: (value) {
        switch (value) {
          case 'root':
            onOpenLibraryRootSetup();
            break;
          case 'setup':
            onOpenELibrarySetup();
            break;
        }
      },
    );

    final title = Text(
      'eLibrary',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: libraryScaledTextStyle(
        theme.textTheme.titleLarge,
        libraryTitleScale(fontScale),
        fontWeight: FontWeight.w800,
        color: theme.colorScheme.onSurface,
      ),
    );
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    if (isNarrow) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              bibleButton,
              const SizedBox(width: 12),
              Expanded(child: title),
              journalButton,
              if (!showCaptureImportButton) actionsMenu,
            ],
          ),
          if (showCaptureImportButton)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [captureImportButton, actionsMenu],
              ),
            ),
        ],
      );
    }

    // Wide layout (iPad / macOS): original single-row layout.
    return Row(
      children: [
        bibleButton,
        const SizedBox(width: 12),
        Flexible(child: title),
        const Spacer(),
        journalButton,
        if (showCaptureImportButton) ...[
          captureImportButton,
          const SizedBox(width: 8),
        ],
        actionsMenu,
        const SizedBox(width: 8),
      ],
    );
  }
}

class _LibraryActionsMenu extends StatelessWidget {
  const _LibraryActionsMenu({
    required this.onSelected,
    required this.needsReconnect,
  });

  final ValueChanged<String> onSelected;
  final bool needsReconnect;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Library actions',
      onSelected: onSelected,
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'setup', child: Text('Download Books')),
        if (needsReconnect)
          const PopupMenuItem(value: 'root', child: Text('Reconnect library')),
      ],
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
              Icons.more_horiz,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              'Menu',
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

class _CaptureImportButton extends StatelessWidget {
  const _CaptureImportButton({
    required this.availableCount,
    required this.loading,
    required this.onPressed,
  });

  final int availableCount;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (loading || availableCount <= 0) {
      return const SizedBox.shrink();
    }

    final label = availableCount == 1
        ? 'Import Ready'
        : 'Import $availableCount Ready';
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: const Icon(Icons.download_outlined),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: libraryControlTextStyle(
          context,
          Theme.of(context).textTheme.labelLarge,
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      style: _libraryTonalButtonStyle(context),
    );
  }
}
