part of 'mobile_pdf_review.dart';

extension _PdfReaderNavigation on _MobilePdfReviewState {
  Widget _readerNavigationPanel() => PdfNavigationPanel(
    isDocumentReadPreview: widget.isDocumentReadPreview,
    document: _document,
    outline: _outline,
    page: _page,
    bookmarks: _reading.bookmarks,
    onPage: _navigate,
    onDestination: _destination,
    searcher: _showSearch ? _searcher : null,
    onSearchJump: _rememberJump,
    onOverview: Platform.isMacOS && _wide
        ? () => setState(() => _showOverview = true)
        : null,
  );
}

class PdfNavigationPanel extends StatefulWidget {
  const PdfNavigationPanel({
    super.key,
    required this.document,
    required this.outline,
    required this.page,
    required this.bookmarks,
    required this.onPage,
    required this.onDestination,
    this.searcher,
    this.onSearchJump,
    this.onOverview,
    this.isDocumentReadPreview = false,
  });
  final PdfDocument? document;
  final List<PdfOutlineNode> outline;
  final int page;
  final List<int> bookmarks;
  final ValueChanged<int> onPage;
  final ValueChanged<PdfDest> onDestination;

  final PdfTextSearcher? searcher;
  final VoidCallback? onSearchJump;
  final VoidCallback? onOverview;
  final bool isDocumentReadPreview;

  @override
  State<PdfNavigationPanel> createState() => _PdfNavigationPanelState();
}

class _PdfNavigationPanelState extends State<PdfNavigationPanel> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(PdfNavigationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final target = (widget.page - 1) * 208.0;
        if (target < _scroll.offset ||
            target + 208 >
                _scroll.offset + _scroll.position.viewportDimension) {
          _scroll.animateTo(
            target.clamp(0, _scroll.position.maxScrollExtent),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<Widget> _nodes(List<PdfOutlineNode> nodes) => [
    for (final node in nodes)
      if (node.children.isNotEmpty)
        ExpansionTile(
          title: Text(node.title, style: const TextStyle(fontSize: 13)),
          leading: node.dest == null
              ? null
              : IconButton(
                  tooltip: 'Go to section',
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  onPressed: () => widget.onDestination(node.dest!),
                ),
          children: _nodes(node.children),
        )
      else
        ListTile(
          dense: true,
          title: Text(node.title, style: const TextStyle(fontSize: 13)),
          onTap: node.dest == null
              ? null
              : () => widget.onDestination(node.dest!),
        ),
  ];

  Widget _pageItem(BuildContext context, int index) => InkWell(
    onTap: () => widget.onPage(index + 1),
    child: Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
      decoration: BoxDecoration(
        color: widget.page == index + 1
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 145,
            child: PdfPageView(
              document: widget.document,
              pageNumber: index + 1,
              maximumDpi: 90,
            ),
          ),
          const SizedBox(height: 6),
          Text('${index + 1}', semanticsLabel: 'Page ${index + 1}'),
        ],
      ),
    ),
  );

  Widget _pages(BuildContext context) => widget.onOverview != null
      ? Center(
          child: TextButton.icon(
            onPressed: widget.onOverview,
            icon: const Icon(Icons.grid_view),
            label: const Text('Show all pages'),
          ),
        )
      : widget.document == null
      ? const Center(child: CircularProgressIndicator())
      : ListView.builder(
          controller: _scroll,
          itemExtent: 208,
          itemCount: widget.document!.pages.length,
          itemBuilder: _pageItem,
        );

  Widget _contents() => widget.outline.isEmpty
      ? Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            widget.isDocumentReadPreview
                ? 'This reading copy has no contents. Use Pages or search to find a passage.'
                : 'This PDF has no linked contents. Use thumbnails or search to find a passage.',
          ),
        )
      : ListView(children: _nodes(widget.outline));

  Widget _bookmarks() => widget.bookmarks.isEmpty
      ? const Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'Bookmark a page using the bookmark button. Your saved pages will appear here.',
          ),
        )
      : ListView(
          children: [
            for (final mark in widget.bookmarks)
              ListTile(
                leading: const Icon(Icons.bookmark),
                title: Text('Page $mark'),
                selected: mark == widget.page,
                onTap: () => widget.onPage(mark),
              ),
          ],
        );

  @override
  Widget build(BuildContext context) => widget.searcher != null
      ? PdfSearchResults(
          searcher: widget.searcher!,
          onJump: widget.onSearchJump,
        )
      : DefaultTabController(
          length: 3,
          initialIndex: widget.onOverview == null ? 0 : 1,
          child: Column(
            children: [
              TabBar(
                onTap: (index) {
                  if (index == 0) widget.onOverview?.call();
                },
                tabs: const [
                  Tab(icon: Icon(Icons.grid_view), text: 'Pages'),
                  Tab(icon: Icon(Icons.list), text: 'Contents'),
                  Tab(icon: Icon(Icons.bookmarks_outlined), text: 'Bookmarks'),
                ],
                labelPadding: EdgeInsets.zero,
                labelStyle: const TextStyle(fontSize: 11),
              ),
              Expanded(
                child: TabBarView(
                  children: [_pages(context), _contents(), _bookmarks()],
                ),
              ),
            ],
          ),
        );
}
