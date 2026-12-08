part of 'mobile_pdf_review.dart';

extension _PdfReaderView on _MobilePdfReviewState {
  PdfPressDragSelection _createPressDragSelection() =>
      PdfPressDragSelection(_viewer, onSelectionTap: _pdfSelectionMenu);
  void _scrollPdfHorizontally(bool right) =>
      _scrollPdfScreen(right, horizontal: true);

  void _scrollPdfScreen(bool down, {bool horizontal = false}) {
    if (!_viewer.isReady || _pdfBusy) return;
    final zoom = _viewer.currentZoom;
    final target = pdfScreenScrollTarget(
      center: _viewer.centerPosition,
      viewport: _viewer.viewSize,
      zoom: zoom,
      down: down,
      horizontal: horizontal,
    );
    unawaited(
      _viewer.goTo(
        _viewer.calcMatrixFor(target, zoom: zoom),
        duration: const Duration(milliseconds: 160),
      ),
    );
  }

  Widget _pdfCanvas(bool desktop) => FutureBuilder<void>(
    future: _settings,
    builder: (context, snapshot) =>
        snapshot.connectionState != ConnectionState.done
        ? const Center(child: CircularProgressIndicator())
        : _buildPdfViewer(context, desktop),
  );

  Widget _buildPdfViewer(BuildContext context, bool desktop) => Listener(
    onPointerDown: desktop ? _pressDrag.pointerDown : null,
    onPointerMove: desktop ? _pressDrag.pointerMove : null,
    onPointerUp: desktop ? _pressDrag.pointerUp : null,
    onPointerCancel: desktop ? (_) => _pressDrag.cancel() : null,
    child: PdfViewer.file(
      _pdfPath,
      key: ValueKey('pdf:$_fileRevision:$_pdfPath'),
      controller: _viewer,
      initialPageNumber: _reading.page,
      params: _pdfViewerParams(desktop),
    ),
  );

  PdfViewerParams _pdfViewerParams(bool desktop) => PdfViewerParams(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
    onKey: desktop ? _onPdfKey : null,
    onGeneralTap: desktop ? _pressDrag.onGeneralTap : null,
    // Two-finger pinch zoom and panning remain enabled on iOS.
    scaleEnabled: true,
    panEnabled: true,
    margin: 16,
    maxImageBytesCachedOnMemory: 32 * 1024 * 1024,
    layoutPages: switch (_reading.layout) {
      PdfReadingLayout.continuous => null,
      PdfReadingLayout.horizontal => pdfHorizontalLayout,
      PdfReadingLayout.facing => pdfFacingLayout,
    },
    calculateInitialPageNumber: (doc, _) =>
        _reading.page.clamp(1, doc.pages.length),
    onViewerReady: _viewerReady,
    onPageChanged: _pageChanged,
    textSelectionParams: PdfTextSelectionParams(
      enabled: true,
      enableSelectionHandles: desktop ? true : null,
      onTextSelectionChange: _textSelectionChanged,
    ),
    pageOverlaysBuilder: _directMode && !_textSelecting
        ? _pdfPageOverlays
        : null,
    linkHandlerParams: _directMode
        ? null
        : PdfLinkHandlerParams(onLinkTap: _link, linkColor: Colors.transparent),
    buildContextMenu: _pdfContextMenu,
    pagePaintCallbacks: _searcher == null
        ? const []
        : [_searcher!.pageTextMatchPaintCallback],
    errorBannerBuilder: (context, error, stackTrace, documentRef) => Center(
      child: Text(
        'Could not open this PDF. Return to Journal and choose it again from Files.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      ),
    ),
  );

  Widget? _pdfContextMenu(
    BuildContext context,
    PdfViewerContextMenuBuilderParams params,
  ) {
    final items = _pdfTextMenuItems(params);
    if (items.isEmpty) return null;
    return Align(
      alignment: Alignment.topLeft,
      child: Listener(
        onPointerDown: _pressDrag.protectPointer,
        child: AdaptiveTextSelectionToolbar.buttonItems(
          anchors: TextSelectionToolbarAnchors(
            primaryAnchor: params.anchorA,
            secondaryAnchor: params.anchorB,
          ),
          buttonItems: items,
        ),
      ),
    );
  }

  List<ContextMenuButtonItem> _pdfTextMenuItems(
    PdfViewerContextMenuBuilderParams params,
  ) {
    final selection = params.textSelectionDelegate;
    final items = [
      if (params.isTextSelectionEnabled &&
          selection.isCopyAllowed &&
          selection.hasSelectedText)
        ContextMenuButtonItem(
          onPressed: selection.copyTextSelection,
          type: ContextMenuButtonType.copy,
        ),
      if (params.isTextSelectionEnabled && !selection.isSelectingAllText)
        ContextMenuButtonItem(
          onPressed: selection.selectAllText,
          type: ContextMenuButtonType.selectAll,
        ),
    ];
    if (_directMode && selection.hasSelectedText && !_pdfBusy && !_saving) {
      items.insert(
        items.isEmpty ? 0 : 1,
        ContextMenuButtonItem(
          label: 'Delete',
          onPressed: () => unawaited(_deletePdfTextSelection()),
        ),
      );
    }
    _selectionActions(params, items);
    if (!_directMode && Platform.isMacOS) {
      items.add(
        ContextMenuButtonItem(
          label: 'Edit PDF…',
          onPressed: () {
            params.dismissContextMenu();
            unawaited(_enterPdfEditing());
          },
        ),
      );
    }
    return items;
  }

  void _deletePdfSelection() {
    if (_textSelecting) {
      unawaited(_deletePdfTextSelection());
    } else {
      _deleteSelectedPdfObject();
    }
  }

  Future<void> _deletePdfTextSelection() async {
    if (!_directMode || _pdfBusy || _saving || !_viewer.isReady) return;
    final selection = _viewer.textSelectionDelegate;
    final expected = selection.textSelectionPointRange;
    if (expected == null) return;
    final revision = _fileRevision;
    final ranges = await selection.getSelectedTextRanges();
    final current = selection.textSelectionPointRange;
    if (!mounted ||
        _pdfBusy ||
        revision != _fileRevision ||
        ranges.isEmpty ||
        current?.start != expected.start ||
        current?.end != expected.end) {
      return;
    }
    await _mutatePdf(
      (doc) => _pdfEditor!.deleteTextSelection(doc, ranges),
      keepSelection: false,
    );
  }

  Future<void> _pdfSelectionMenu(Offset position) async {
    if (!mounted ||
        !_viewer.isReady ||
        !_viewer.textSelectionDelegate.hasSelectedText) {
      return;
    }
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = box.globalToLocal(position);
    final items = _pdfTextMenuItems(
      PdfViewerContextMenuBuilderParams(
        isTextSelectionEnabled: true,
        anchorA: point,
        textSelectionDelegate: _viewer.textSelectionDelegate,
        dismissContextMenu: () {},
        contextMenuFor: PdfViewerPart.selectedText,
      ),
    );
    final labels = MaterialLocalizations.of(context);
    final item = await showMenu<ContextMenuButtonItem>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(point.dx, point.dy, 0, 0),
        box.size,
      ),
      items: [
        for (final item in items)
          PopupMenuItem(
            value: item,
            child: Text(
              item.label ??
                  (item.type == ContextMenuButtonType.copy
                      ? labels.copyButtonLabel
                      : labels.selectAllButtonLabel),
            ),
          ),
      ],
    );
    if (mounted) item?.onPressed?.call();
  }

  Future<void> _pdfObjectMenu(Offset position) async {
    final object = _selectedObject;
    if (_pdfBusy || object == null) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = overlay.globalToLocal(position);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(point.dx, point.dy, 0, 0),
        overlay.size,
      ),
      items: [
        if (object.kind == PdfObjectKind.text)
          const PopupMenuItem(value: 'text', child: Text('Edit text…')),
        const PopupMenuItem(value: 'geometry', child: Text('Position & size…')),
        if (object.kind == PdfObjectKind.image)
          const PopupMenuItem(value: 'image', child: Text('Replace image…')),
        PopupMenuItem(
          value: 'delete',
          child: Text(switch (object.kind) {
            PdfObjectKind.text => 'Delete line',
            PdfObjectKind.image => 'Delete image',
            PdfObjectKind.group => 'Delete object',
          }),
        ),
      ],
    );
    if (!mounted || _pdfBusy || _selectedObject != object) return;
    switch (action) {
      case 'text':
        await _editSelectedText();
      case 'geometry':
        await _geometry();
      case 'image':
        await _pickPdfImage(replace: true);
      case 'delete':
        _deleteSelectedPdfObject();
    }
  }

  bool _isTextDeleteKey(LogicalKeyboardKey key) =>
      _directMode &&
      _textSelecting &&
      (key == LogicalKeyboardKey.delete ||
          key == LogicalKeyboardKey.backspace) &&
      !HardwareKeyboard.instance.isMetaPressed &&
      !HardwareKeyboard.instance.isControlPressed &&
      !HardwareKeyboard.instance.isAltPressed;

  bool? _onPdfKey(
    PdfViewerKeyHandlerParams params,
    LogicalKeyboardKey key,
    bool isRealKeyPress,
  ) {
    if (_isTextDeleteKey(key)) {
      _deletePdfSelection();
      return true;
    }
    final down = pdfScreenScrollDirection(key);
    final right = pdfHorizontalScrollDirection(key);
    if ((down == null && right == null) ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return null;
    }
    if (right != null) {
      _scrollPdfHorizontally(right);
    } else {
      _scrollPdfScreen(down!);
    }
    return true;
  }

  void _panPdfPage(Offset delta) {
    if (!_viewer.isReady || _pdfBusy) return;
    final matrix = _viewer.value.clone();
    matrix.setTranslationRaw(
      matrix.storage[12] + delta.dx,
      matrix.storage[13] + delta.dy,
      0,
    );
    unawaited(_viewer.goTo(matrix, duration: Duration.zero));
  }

  List<Widget> _pdfPageOverlays(
    BuildContext context,
    Rect pageRect,
    PdfPage page,
  ) {
    unawaited(_loadPageObjects(page.pageNumber));
    return [
      Positioned.fill(
        child: PdfObjectEditOverlay(
          page: page,
          size: pageRect.size,
          objects: _pageObjects[page.pageNumber] ?? const [],
          busy: _pdfBusy,
          onPanPage: _panPdfPage,
          onHoldText: _pressDrag.beginAtGlobal,
          onContextMenu: (point) => unawaited(_pdfObjectMenu(point)),
          selected: _selectedPage == page.pageNumber ? _selectedObject : null,
          inserting: _pendingText != null || _pendingImage != null,
          onSelect: (object) => _selectPdfObject(page.pageNumber, object),
          onEditText: _editSelectedText,
          onPlace: (point) => _placePdfObject(page, pageRect.size, point),
          onTransform: (bounds) {
            final object = _selectedObject;
            if (object != null) {
              _mutatePdf(
                (doc) =>
                    _pdfEditor!.transform(doc, page.pageNumber, object, bounds),
              );
            }
          },
        ),
      ),
    ];
  }
}
