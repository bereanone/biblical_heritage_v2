part of 'mobile_pdf_review.dart';

/// Names the temporary reading view for its editable source document and
/// keeps PDF export separate from returning to the Journal editor.
extension _PdfDocumentHeader on _MobilePdfReviewState {
  AppBar _pdfAppBar(BuildContext context, bool desktop) => AppBar(
    automaticallyImplyLeading: false,
    leading: IconButton(
      tooltip: widget.isDocumentReadPreview
          ? 'Back to editable document'
          : 'Close PDF',
      icon: const Icon(Icons.arrow_back),
      onPressed: _saving || _editBusy ? null : _requestClose,
    ),
    backgroundColor: desktop ? Theme.of(context).colorScheme.surface : null,
    surfaceTintColor: desktop ? Colors.transparent : null,
    elevation: 0,
    title: _pdfHeaderTitle(context, desktop),
    actions: _pdfHeaderActions(desktop),
  );

  Widget _pdfHeaderTitle(BuildContext context, bool desktop) => Tooltip(
    message: widget.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (desktop)
          Text(
            widget.isDocumentReadPreview
                ? 'READ VIEW · ${widget.sourceDocumentName ?? 'JOURNAL DOCUMENT'}'
                : _directMode
                ? 'PDF EDITOR'
                : 'PDF READER',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        Text(
          widget.isDocumentReadPreview
              ? widget.title
              : widget.title.toLowerCase().endsWith('.pdf')
              ? widget.title
              : '${widget.title}.pdf',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ],
    ),
  );

  List<Widget> _pdfHeaderActions(bool desktop) => [
    if (widget.isDocumentReadPreview && desktop)
      TextButton.icon(
        onPressed: _pdfBusy || _saving ? null : _editDocument,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Edit document'),
      ),
    if (!widget.isDocumentReadPreview &&
        (widget.onSaveCopy != null || widget.onSaveEditedCopy != null))
      PdfSaveCopyButton(
        labeled: desktop,
        saving: _saving,
        edited: _editHistory != null,
        exportPreview: widget.isExportPreview,
        onSave: _saving || _pdfBusy || !_canSaveCopy ? null : _saveCopy,
      ),
    if (desktop) _pageOverviewButton(),
    _navigationButton(),
    _searchButton(),
    _bookmarkButton(),
    _readingOptions(),
  ];

  Widget _pageOverviewButton() => TextButton.icon(
    onPressed: _pageCount == 0 || _pdfBusy
        ? null
        : () => setState(() => _showOverview = !_showOverview),
    icon: Icon(_showOverview ? Icons.description_outlined : Icons.grid_view),
    label: Text(
      _showOverview
          ? widget.isDocumentReadPreview
                ? 'Reading view'
                : 'Document'
          : 'All pages',
    ),
  );

  Widget _navigationButton() => IconButton(
    tooltip: 'Thumbnails, contents and bookmarks',
    icon: const Icon(Icons.view_sidebar_outlined),
    onPressed: () {
      if (_wide) {
        setState(() => _showPanel = !_showPanel);
      } else {
        _scaffold.currentState?.openDrawer();
      }
    },
  );

  Widget _searchButton() => IconButton(
    tooltip: _showSearch
        ? 'Close search'
        : widget.isDocumentReadPreview
        ? 'Find in document'
        : 'Find in PDF',
    icon: Icon(_showSearch ? Icons.search_off : Icons.search),
    onPressed: _pageCount == 0 || _importing ? null : _toggleSearch,
  );

  Widget _bookmarkButton() => IconButton(
    tooltip: _reading.bookmarks.contains(_page)
        ? 'Remove page bookmark'
        : 'Bookmark this page',
    icon: Icon(
      _reading.bookmarks.contains(_page)
          ? Icons.bookmark
          : Icons.bookmark_border,
    ),
    onPressed: _pageCount == 0 ? null : _bookmark,
  );
}
