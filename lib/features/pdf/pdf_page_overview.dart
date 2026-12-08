import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

/// A separate full-width contact sheet; it never squeezes the reading canvas.
class PdfPageOverview extends StatefulWidget {
  const PdfPageOverview({
    super.key,
    required this.document,
    required this.pageCount,
    required this.currentPage,
    required this.bookmarks,
    this.backLabel = 'Back to document',
    required this.onPage,
    required this.onClose,
  });
  final PdfDocument? document;
  final int pageCount, currentPage;
  final List<int> bookmarks;
  final String backLabel;
  final ValueChanged<int> onPage;
  final VoidCallback onClose;
  @override
  State<PdfPageOverview> createState() => _PdfPageOverviewState();
}

class _PdfPageOverviewState extends State<PdfPageOverview> {
  final _scroll = ScrollController();
  bool _positioned = false;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Text('All pages', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 12),
              Text('${widget.pageCount} pages'),
              const Spacer(),
              TextButton.icon(
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
                label: Text(widget.backLabel),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 20.0;
              final columns = ((constraints.maxWidth - 40) / 210).floor().clamp(
                1,
                8,
              );
              final width =
                  (constraints.maxWidth - 40 - (columns - 1) * gap) / columns;
              final height = width * 1.3 + 40;
              if (!_positioned && widget.pageCount > 0) {
                _positioned = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_scroll.hasClients) return;
                  final row =
                      (widget.currentPage.clamp(1, widget.pageCount) - 1) ~/
                      columns;
                  _scroll.jumpTo(
                    (row * (height + gap)).clamp(
                      0,
                      _scroll.position.maxScrollExtent,
                    ),
                  );
                });
              }
              return Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: GridView.builder(
                  key: const ValueKey('pdf-page-overview-grid'),
                  controller: _scroll,
                  padding: const EdgeInsets.all(20),
                  itemCount: widget.pageCount,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: height,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                  ),
                  itemBuilder: (context, index) {
                    final page = index + 1,
                        selected = page == widget.currentPage;
                    final colors = Theme.of(context).colorScheme;
                    return Semantics(
                      button: true,
                      selected: selected,
                      label: 'Open page $page',
                      child: InkWell(
                        key: ValueKey('pdf-overview-page-$page'),
                        onTap: () => widget.onPage(page),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.primary.withValues(alpha: .15)
                                : colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected ? colors.primary : colors.outline,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Expanded(
                                child: IgnorePointer(
                                  child: PdfPageView(
                                    document: widget.document,
                                    pageNumber: page,
                                    maximumDpi: 90,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'Page $page',
                                    style: TextStyle(
                                      color: selected
                                          ? colors.primary
                                          : colors.onSurface,
                                    ),
                                  ),
                                  if (widget.bookmarks.contains(page)) ...[
                                    const SizedBox(width: 5),
                                    Icon(
                                      Icons.bookmark,
                                      size: 14,
                                      color: colors.primary,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
