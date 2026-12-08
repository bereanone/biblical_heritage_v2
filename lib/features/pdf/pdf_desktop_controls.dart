import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'pdf_reading_state.dart';

class PdfDesktopToolbar extends StatelessWidget {
  const PdfDesktopToolbar({
    super.key,
    required this.controller,
    required this.page,
    required this.pageCount,
    required this.layout,
    required this.onPage,
    required this.onScroll,
    required this.onScrollHorizontal,
    required this.onPrevious,
    required this.onNext,
    required this.onBack,
    required this.onForward,
    required this.onFit,
    required this.onLayout,
  });
  final PdfViewerController controller;
  final int page, pageCount;
  final PdfReadingLayout layout;
  final VoidCallback onPage;
  final ValueChanged<bool> onScroll, onScrollHorizontal;
  final VoidCallback? onPrevious, onNext, onBack, onForward;
  final void Function(bool width) onFit;
  final ValueChanged<PdfReadingLayout> onLayout;

  Widget _button(String label, IconData icon, VoidCallback? action) =>
      IconButton(
        tooltip: label,
        onPressed: action,
        icon: Icon(icon, size: 19),
        style: IconButton.styleFrom(
          minimumSize: const Size(32, 32),
          padding: const EdgeInsets.all(6),
        ),
      );
  Widget get _divider =>
      const SizedBox(height: 24, child: VerticalDivider(width: 20));

  @override
  Widget build(BuildContext context) {
    final ready = pageCount > 0;
    return Container(
      height: 49,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).dividerColor),
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  _button(
                    'Back to previous location',
                    Icons.arrow_back,
                    onBack,
                  ),
                  _button(
                    'Forward to next location',
                    Icons.arrow_forward,
                    onForward,
                  ),
                  _divider,
                  _button(
                    'Scroll left one screen',
                    Icons.chevron_left,
                    ready ? () => onScrollHorizontal(false) : null,
                  ),
                  _button(
                    'Scroll right one screen',
                    Icons.chevron_right,
                    ready ? () => onScrollHorizontal(true) : null,
                  ),
                  _button(
                    'Scroll up one screen',
                    Icons.keyboard_arrow_up,
                    ready ? () => onScroll(false) : null,
                  ),
                  _button(
                    'Scroll down one screen',
                    Icons.keyboard_arrow_down,
                    ready ? () => onScroll(true) : null,
                  ),
                  _divider,
                  _button(
                    'Previous page',
                    Icons.keyboard_double_arrow_left,
                    onPrevious,
                  ),
                  Tooltip(
                    message: 'Go to page',
                    child: OutlinedButton(
                      onPressed: ready ? onPage : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(94, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      child: Text(
                        ready ? '$page  /  $pageCount' : 'Opening…',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  _button(
                    'Next page',
                    Icons.keyboard_double_arrow_right,
                    onNext,
                  ),
                  _divider,
                  _button(
                    'Zoom out',
                    Icons.remove,
                    ready ? () => controller.zoomDown() : null,
                  ),
                  ListenableBuilder(
                    listenable: controller,
                    builder: (context, _) => PopupMenuButton<double>(
                      tooltip: 'Zoom percentage',
                      enabled: ready,
                      onSelected: (zoom) => controller.goTo(
                        controller.calcMatrixFor(
                          controller.centerPosition,
                          zoom: zoom,
                        ),
                      ),
                      itemBuilder: (_) => [
                        for (final zoom in [.5, .75, 1.0, 1.25, 1.5, 2.0, 3.0])
                          PopupMenuItem(
                            value: zoom,
                            child: Text('${(zoom * 100).round()}%'),
                          ),
                      ],
                      child: SizedBox(
                        width: 65,
                        child: Center(
                          child: Text(
                            controller.isReady
                                ? '${(controller.currentZoom * 100).round()}% ▾'
                                : '—',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _button(
                    'Zoom in',
                    Icons.add,
                    ready ? () => controller.zoomUp() : null,
                  ),
                  _divider,
                  TextButton(
                    onPressed: ready ? () => onFit(false) : null,
                    child: const Text(
                      'Fit page',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: ready ? () => onFit(true) : null,
                    child: const Text(
                      'Fit width',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  _divider,
                  PopupMenuButton<PdfReadingLayout>(
                    tooltip: 'Page layout',
                    enabled: ready,
                    onSelected: onLayout,
                    itemBuilder: (_) => [
                      for (final item in PdfReadingLayout.values)
                        CheckedPopupMenuItem(
                          value: item,
                          checked: item == layout,
                          child: Text(_label(item)),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          Icon(
                            layout == PdfReadingLayout.facing
                                ? Icons.menu_book_outlined
                                : Icons.view_day_outlined,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _label(layout),
                            style: const TextStyle(fontSize: 12),
                          ),
                          const Icon(Icons.expand_more, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _label(PdfReadingLayout value) => switch (value) {
    PdfReadingLayout.continuous => 'Continuous',
    PdfReadingLayout.horizontal => 'Horizontal',
    PdfReadingLayout.facing => 'Two pages',
  };
}

class PdfSearchResults extends StatelessWidget {
  const PdfSearchResults({super.key, required this.searcher, this.onJump});
  final PdfTextSearcher searcher;
  final VoidCallback? onJump;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: searcher,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            searcher.pattern == null
                ? 'SEARCH THIS DOCUMENT'
                : '${searcher.matches.length} results${searcher.isSearching ? ' · searching…' : ''}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: .6,
            ),
          ),
        ),
        if (searcher.isSearching)
          LinearProgressIndicator(value: searcher.searchProgress),
        Expanded(
          child: searcher.matches.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    searcher.pattern == null
                        ? 'Enter a word or phrase above. Results appear here with their page numbers.'
                        : searcher.isSearching
                        ? 'Searching pages…'
                        : 'No matching text found. Image-only PDFs need searchable text.',
                  ),
                )
              : ListView.separated(
                  itemCount: searcher.matches.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final match = searcher.matches[index];
                    final text = match.pageText.fullText;
                    final start = (match.start - 45).clamp(0, text.length);
                    final end = (match.end + 75).clamp(0, text.length);
                    return ListTile(
                      selected: searcher.currentIndex == index,
                      selectedTileColor: Theme.of(
                        context,
                      ).colorScheme.primaryContainer.withValues(alpha: .45),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      title: Text(
                        'Page ${match.pageNumber}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${start > 0 ? '…' : ''}${text.substring(start, match.start).replaceAll(RegExp(r'\s+'), ' ')}',
                            ),
                            TextSpan(
                              text: match.text,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.primaryContainer,
                              ),
                            ),
                            TextSpan(
                              text:
                                  '${text.substring(match.end, end).replaceAll(RegExp(r'\s+'), ' ')}${end < text.length ? '…' : ''}',
                            ),
                          ],
                        ),
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, height: 1.5),
                      ),
                      onTap: () {
                        onJump?.call();
                        searcher.goToMatchOfIndex(index);
                        searcher.notifyListeners();
                      },
                    );
                  },
                ),
        ),
      ],
    ),
  );
}
