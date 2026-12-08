import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as raster;

import 'pdf_journal_import.dart';
import 'pdf_reading_state.dart';
import 'pdf_reader_layout.dart';
import 'pdf_contents.dart';
import 'pdf_object_edit.dart';
import 'pdf_edit_history.dart';
import 'pdf_edit_controls.dart';
import 'pdf_document_actions.dart';
import 'pdf_press_drag_selection.dart';
import 'pdf_desktop_controls.dart';
import 'pdf_page_overview.dart';
import 'pdf_tag_send.dart';

part 'pdf_reader_view.dart';
part 'pdf_document_session.dart';
part 'pdf_document_header.dart';
part 'pdf_navigation_panel.dart';

typedef MobilePdfReviewResult = ({
  bool saved,
  String? quote,
  EditablePdfText? editableText,
});

class MobilePdfReview extends StatefulWidget {
  const MobilePdfReview({
    super.key,
    required this.file,
    required this.title,
    required this.allowInsert,
    required this.allowEdit,
    this.onSaveCopy,
    this.onSaveEditedCopy,
    this.rememberReadingPosition = true,
    this.isExportPreview = false,
    this.isDocumentReadPreview = false,
    this.sourceDocumentName,
    this.readingIdentity,
    this.onEditDocument,
    this.objectEditor,
  });

  final PdfObjectEditor? objectEditor;
  final File file;
  final String title;
  final bool allowInsert;
  final bool allowEdit;
  final Future<bool> Function()? onSaveCopy;
  final Future<bool> Function(Uint8List bytes)? onSaveEditedCopy;
  final bool rememberReadingPosition;
  final bool isExportPreview;
  final bool isDocumentReadPreview;
  final String? sourceDocumentName;
  final String? readingIdentity;
  final Future<bool> Function(BuildContext, PdfReadingState)? onEditDocument;

  @override
  State<MobilePdfReview> createState() => _MobilePdfReviewState();
}

class _MobilePdfReviewState extends State<MobilePdfReview> {
  final _viewer = PdfViewerController();
  late final _pressDrag = _createPressDragSelection();
  final _pdfObjectFocus = FocusNode(debugLabel: 'PDF object selection');
  PdfTextSearcher? _searcher;
  final _scaffold = GlobalKey<ScaffoldState>();
  late final _store = PdfReadingStore(
    widget.readingIdentity ?? widget.file.path,
  );
  late final Future<void> _settings = _loadPdfWorkspace();
  PdfReadingState _reading = const PdfReadingState();
  PdfDocument? _document;
  List<PdfOutlineNode> _outline = const [];
  Timer? _saveTimer;
  bool _showPanel = true;
  bool _showOverview = false;
  bool _wide = false;
  bool _showSearch = false, _textSelecting = false;
  bool _saved = false;
  bool _openingWorkspace = true, _recoveredPdfDraft = false;
  bool _saving = false;
  bool _importing = false;
  bool _switchingView = false;
  bool _directMode = false, _editBusy = false, _loadingRevision = false;
  int _fileRevision = 0, _selectedPage = 0;
  List<double>? _restorePdfMatrix;
  ({int page, int index})? _restorePdfSelection;
  PdfObjectEditor? _pdfEditor;
  PdfEditHistory? _editHistory;
  PdfEditableObject? _selectedObject;
  final _pageObjects = <int, List<PdfEditableObject>>{};
  final _objectsLoading = <int>{};
  PdfTextEdit? _pendingText;
  ({Uint8List pixels, int width, int height})? _pendingImage;
  String get _pdfPath => _editHistory?.current.path ?? widget.file.path;
  bool get _pdfBusy => _openingWorkspace || _editBusy || _loadingRevision;

  void _editError(Object error) {
    if (!mounted) return;
    final message = error is FormatException
        ? error.message
        : 'Could not complete the PDF edit: $error';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _enterPdfEditing() async {
    if (_pdfBusy || _document == null || !Platform.isMacOS) return;
    setState(() => _editBusy = true);
    try {
      _pdfEditor ??= widget.objectEditor ?? PdfObjectEditor();
      if (!await _pdfEditor!.canModify(_document!)) {
        throw const FormatException(
          'This PDF does not permit changes to page content.',
        );
      }
      if (_editHistory == null) {
        final root = await getApplicationSupportDirectory();
        _editHistory = await PdfEditHistory.open(
          widget.file,
          Directory('${root.path}/PdfEditDrafts'),
          widget.readingIdentity ?? widget.file.path,
        );
        if (!mounted) return;
        _changePdfRevision();
      }
      if (mounted) {
        setState(() {
          _directMode = true;
          _showPanel = true;
          _showSearch = false;
        });
      }
    } catch (error) {
      _editError(error);
    } finally {
      if (mounted) setState(() => _editBusy = false);
    }
  }

  void _changePdfRevision({bool keepSelection = true}) {
    _pressDrag.cancel();
    _textSelecting = false;
    if (_viewer.isReady && !_loadingRevision) {
      _restorePdfMatrix = _viewer.value.storage.toList();
    }
    _restorePdfSelection = keepSelection && _selectedObject != null
        ? (page: _selectedPage, index: _selectedObject!.index)
        : null;
    _pageObjects.clear();
    _objectsLoading.clear();
    _selectedObject = null;
    _selectedPage = 0;
    _searcher?.dispose();
    _searcher = null;
    setState(() {
      _fileRevision++;
      _loadingRevision = true;
      _document = null;
    });
  }

  Future<void> _loadPageObjects(int page) async {
    final document = _document, editor = _pdfEditor;
    if (!_directMode ||
        document == null ||
        editor == null ||
        _pageObjects.containsKey(page) ||
        !_objectsLoading.add(page)) {
      return;
    }
    final revision = _fileRevision;
    try {
      final objects = await _viewer.useDocument<List<PdfEditableObject>>(
        (retained) => editor.objects(retained, page),
      );
      if (mounted && revision == _fileRevision) {
        setState(() {
          _pageObjects[page] = objects ?? const [];
          if (_restorePdfSelection?.page == page) {
            final index = _restorePdfSelection!.index;
            _selectedObject = (objects ?? const <PdfEditableObject>[])
                .where((object) => object.index == index)
                .firstOrNull;
            _selectedPage = page;
            _restorePdfSelection = null;
          }
        });
      }
    } catch (error) {
      if (revision == _fileRevision) _editError(error);
    } finally {
      if (revision == _fileRevision) _objectsLoading.remove(page);
    }
  }

  Future<void> _mutatePdf(
    Future<void> Function(PdfDocument document) action, {
    bool keepSelection = true,
  }) async {
    final document = _document, history = _editHistory;
    if (_pdfBusy || document == null || history == null) return;
    setState(() => _editBusy = true);
    PdfDocument? working;
    try {
      // Keep the displayed document immutable: undo may reuse its cached handle.
      working = await PdfDocument.openFile(history.current.path);
      await action(working);
      await history.commit(await working.encodePdf());
      if (mounted) _changePdfRevision(keepSelection: keepSelection);
    } catch (error) {
      _editError(error);
    } finally {
      await working?.dispose();
      if (mounted) setState(() => _editBusy = false);
    }
  }

  Future<void> _pdfUndo(bool redo) async {
    if (_pdfBusy || _editHistory == null) return;
    setState(() => _editBusy = true);
    try {
      if (redo) {
        await _editHistory!.redo();
      } else {
        await _editHistory!.undo();
      }
      if (mounted) _changePdfRevision();
    } catch (error) {
      _editError(error);
    } finally {
      if (mounted) setState(() => _editBusy = false);
    }
  }

  void _textSelectionChanged(PdfTextSelection selection) {
    if (!mounted || selection.hasSelectedText == _textSelecting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_viewer.isReady) return;
      final active = _viewer.textSelectionDelegate.hasSelectedText;
      if (active == _textSelecting) return;
      setState(() {
        _textSelecting = active;
        if (active) _selectedObject = null;
      });
    });
  }

  void _selectPdfObject(int page, PdfEditableObject? object) {
    if (_pdfBusy) return;
    setState(() {
      _selectedObject = object;
      _selectedPage = page;
      _pendingText = null;
      _pendingImage = null;
    });
    _pdfObjectFocus.requestFocus();
    if (object != null && _viewer.isReady) {
      unawaited(
        _viewer.ensureVisible(
          _viewer.calcRectForRectInsidePage(
            pageNumber: page,
            rect: object.bounds,
          ),
          margin: 24,
        ),
      );
    }
  }

  Future<void> _editSelectedText() async {
    final object = _selectedObject, page = _selectedPage;
    if (object?.kind != PdfObjectKind.text || _pdfBusy) return;
    final edit = await showPdfTextEditor(context, object: object);
    if (edit != null && mounted) {
      await _mutatePdf(
        (doc) => _pdfEditor!.replaceText(doc, page, object!, edit),
        keepSelection: edit.text.trim().isNotEmpty,
      );
    }
  }

  void _deleteSelectedPdfObject() {
    final object = _selectedObject, page = _selectedPage;
    if (!_directMode || _textSelecting || _pdfBusy || object == null) return;
    unawaited(
      _mutatePdf(
        (doc) => _pdfEditor!.delete(doc, page, object),
        keepSelection: false,
      ),
    );
  }

  Future<void> _geometry() async {
    final object = _selectedObject, page = _selectedPage, document = _document;
    if (object == null || document == null || _pdfBusy) return;
    final bounds = await showPdfObjectGeometry(
      context,
      object,
      document.pages[page - 1],
    );
    if (bounds != null && mounted) {
      await _mutatePdf(
        (doc) => _pdfEditor!.transform(doc, page, object, bounds),
      );
    }
  }

  Future<void> _addPdfText() async {
    final edit = await showPdfTextEditor(context);
    if (edit != null && mounted) {
      setState(() {
        _pendingText = edit;
        _pendingImage = null;
        _selectedObject = null;
      });
    }
  }

  Future<void> _pickPdfImage({bool replace = false}) async {
    if (_pdfBusy) return;
    final object = _selectedObject, page = _selectedPage;
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (selection == null || !mounted) return;
      final bytes =
          selection.files.single.bytes ??
          await File(selection.files.single.path!).readAsBytes();
      final image = raster.decodeImage(bytes);
      if (image == null || image.width * image.height > 64000000) {
        throw const FormatException(
          'Choose a PNG, JPEG or another supported image smaller than 64 megapixels.',
        );
      }
      final pixels = image.getBytes(order: raster.ChannelOrder.bgra);
      if (replace && object?.kind == PdfObjectKind.image) {
        await _mutatePdf(
          (doc) => _pdfEditor!.image(
            doc,
            page,
            object!.bounds,
            pixels,
            image.width,
            image.height,
            replacing: object,
          ),
        );
      } else {
        setState(() {
          _pendingImage = (
            pixels: pixels,
            width: image.width,
            height: image.height,
          );
          _pendingText = null;
          _selectedObject = null;
        });
      }
    } catch (error) {
      _editError(error);
    }
  }

  Future<void> _placePdfObject(PdfPage page, Size size, Offset position) async {
    if (_pdfBusy) return;
    final scale = page.height / size.height;
    final x = (position.dx * scale).clamp(
      0.0,
      math.max(0, page.width - 24).toDouble(),
    );
    final y = (position.dy * scale).clamp(
      0.0,
      math.max(0, page.height - 24).toDouble(),
    );
    final text = _pendingText, image = _pendingImage;
    if (text != null) {
      final bounds = Rect.fromLTWH(
        x,
        y,
        math.max(24, page.width - x),
        text.size * 1.25 * text.text.split('\n').length,
      ).toPdfRect(page: page);
      setState(() => _pendingText = null);
      await _mutatePdf(
        (doc) => _pdfEditor!.addText(doc, page.pageNumber, bounds, text),
      );
    } else if (image != null) {
      final width = math.min(200.0, page.width - x),
          height = width * image.height / image.width;
      final bounds = Rect.fromLTWH(x, y, width, height).toPdfRect(page: page);
      setState(() => _pendingImage = null);
      await _mutatePdf(
        (doc) => _pdfEditor!.image(
          doc,
          page.pageNumber,
          bounds,
          image.pixels,
          image.width,
          image.height,
        ),
      );
    }
  }

  Widget _pdfModeBar() => PdfDocumentModeBar(
    editing: _directMode,
    busy: _pdfBusy || _saving,
    dirty: _editHistory?.dirty == true,
    recovered: _recoveredPdfDraft,
    placing: _pendingText != null || _pendingImage != null,
    onRead: () => setState(() {
      _directMode = false;
      _pendingText = null;
      _pendingImage = null;
    }),
    onEdit: _enterPdfEditing,
    onCancelPlacement: () => setState(() {
      _pendingText = null;
      _pendingImage = null;
    }),
  );

  Widget _pdfEditBar() => PdfEditToolbar(
    busy: _pdfBusy,
    canUndo: _editHistory?.canUndo == true,
    canRedo: _editHistory?.canRedo == true,
    onUndo: () => _pdfUndo(false),
    onRedo: () => _pdfUndo(true),
    onAddText: _addPdfText,
    onAddImage: _pickPdfImage,
    selected: _selectedObject,
    textSelected: _textSelecting,
    onText: _editSelectedText,
    onGeometry: _geometry,
    onReplaceImage: () => _pickPdfImage(replace: true),
    onDelete: _deletePdfSelection,
    instruction: _pendingText != null
        ? 'Click a page to place the text.'
        : _pendingImage != null
        ? 'Click a page to place the image.'
        : null,
  );

  Future<void> _requestClose() async {
    if (_editBusy || _saving || !mounted) return;
    if (_editHistory?.dirty == true) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Save PDF changes?'),
          content: const Text(
            'Save an edited PDF copy before closing, or discard these changes.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'cancel'),
              child: const Text('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const Text('Discard changes'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const Text('Save edited copy'),
            ),
          ],
        ),
      );
      if (choice == null || choice == 'cancel') return;
      if (choice == 'save') {
        await _saveCopy();
        if (_editHistory?.dirty == true) return;
      }
    }
    await _editHistory?.discard();
    if (mounted) _close();
  }

  int _page = 1;
  int _pageCount = 0;
  bool _canCopy = false;
  final _back = <int>[];
  final _forward = <int>[];

  void _rememberJump() {
    if (_back.isEmpty || _back.last != _page) _back.add(_page);
    _forward.clear();
    setState(() {});
  }

  void _history(bool back) {
    final from = back ? _back : _forward;
    final to = back ? _forward : _back;
    if (from.isEmpty) return;
    to.add(_page);
    final page = from.removeLast();
    setState(() {});
    _navigate(page, remember: false);
  }

  void _destination(PdfDest dest) {
    _rememberJump();
    _viewer.goToDest(dest);
    if (!_wide) _scaffold.currentState?.closeDrawer();
  }

  void _link(PdfLink link) {
    if (link.dest != null) {
      _destination(link.dest!);
    } else if (link.url case final url?) {
      if (const ['https', 'http', 'mailto'].contains(url.scheme)) {
        unawaited(launchUrl(url));
      }
    }
  }

  @override
  void dispose() {
    _pressDrag.cancel();
    _saveTimer?.cancel();
    _pdfObjectFocus.dispose();
    _persist();
    _searcher?.dispose();
    final history = _editHistory;
    if (history != null && !history.dirty) {
      unawaited(history.discard().catchError((Object _) {}));
    }
    super.dispose();
  }

  void _finishPdfOpening(PdfEditHistory? history) => setState(() {
    _editHistory = history;
    _recoveredPdfDraft = history?.dirty == true;
    _openingWorkspace = false;
  });

  void _persist() {
    if (!widget.rememberReadingPosition) return;
    unawaited(
      _store.save(_reading).catchError((Object _) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not save your PDF reading position.'),
            ),
          );
        }
      }),
    );
  }

  void _viewerReady(PdfDocument document, PdfViewerController controller) {
    if (!mounted) return;
    _searcher?.dispose();
    setState(() {
      _document = document;
      _loadingRevision = false;
      _searcher = PdfTextSearcher(controller);
      _reading = _reading.forPageCount(document.pages.length);
      _page = _reading.page;
      _pageCount = document.pages.length;
      _canCopy = document.permissions?.allowsCopying != false;
    });
    unawaited(_loadOutline());
    if (_directMode) unawaited(_loadPageObjects(_page));
    final restore = _restorePdfMatrix;
    _restorePdfMatrix = null;
    if (restore != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _viewer.isReady) {
          final matrix = _viewer.value.clone();
          matrix.storage.setAll(0, restore);
          _viewer.goTo(matrix, duration: Duration.zero);
        }
      });
    } else if (Platform.isMacOS || _reading.layout == PdfReadingLayout.facing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit(false);
      });
    }
  }

  Future<void> _loadOutline() async {
    try {
      final nodes = await _viewer.useDocument<List<PdfOutlineNode>>(
        (doc) => loadPdfContents(doc),
      );
      if (mounted) setState(() => _outline = nodes ?? const []);
    } catch (_) {
      // A damaged optional outline must not prevent page rendering.
    }
  }

  void _pageChanged(int? page) {
    if (!mounted ||
        _loadingRevision ||
        page == null ||
        page == _page ||
        _pageCount == 0) {
      return;
    }
    setState(() {
      _page = page;
      _reading = PdfReadingState(
        page: page,
        bookmarks: _reading.bookmarks,
        layout: _reading.layout,
      );
    });
    if (_directMode) unawaited(_loadPageObjects(page));
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), _persist);
  }

  void _bookmark() {
    final marks = {..._reading.bookmarks};
    if (!marks.remove(_page)) marks.add(_page);
    setState(
      () => _reading = PdfReadingState(
        page: _page,
        bookmarks: marks.toList()..sort(),
        layout: _reading.layout,
      ),
    );
    _persist();
  }

  void _changeLayout(PdfReadingLayout layout) {
    setState(
      () => _reading = PdfReadingState(
        page: _page,
        bookmarks: _reading.bookmarks,
        layout: layout,
      ),
    );
    _persist();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // pdfrx preserves the old zoom in a layout microtask. Fit after that
      // update so it cannot replace our spread fit with the previous zoom.
      await Future<void>.delayed(Duration.zero);
      if (mounted && _viewer.isReady) _fit(false);
    });
  }

  void _fit(bool width, {int? page}) {
    if (!_viewer.isReady) return;
    if (_reading.layout == PdfReadingLayout.facing) {
      final rects = _viewer.layout.pageLayouts;
      final target = page ?? _page;
      final index = target == 1 ? 0 : 1 + ((target - 2) ~/ 2) * 2;
      var spread = rects[index];
      if (index > 0 && index + 1 < rects.length) {
        spread = spread.expandToInclude(rects[index + 1]);
      }
      final scaleX = (_viewer.viewSize.width - 32) / spread.width;
      final scaleY = (_viewer.viewSize.height - 32) / spread.height;
      final zoom = width || scaleX < scaleY ? scaleX : scaleY;
      _viewer.goTo(_viewer.calcMatrixFor(spread.center, zoom: zoom));
    } else {
      _viewer.goTo(
        width
            ? _viewer.calcMatrixFitWidthForPage(pageNumber: _page)
            : _viewer.calcMatrixForFit(pageNumber: _page),
      );
    }
  }

  void _navigate(int page, {bool remember = true}) {
    if (_viewer.isReady) {
      if (remember && page != _page) _rememberJump();
      if (_reading.layout == PdfReadingLayout.facing) {
        _fit(false, page: page);
      } else {
        _viewer.goToPage(pageNumber: page);
      }
    }
    if (!_wide) _scaffold.currentState?.closeDrawer();
  }

  Widget _withPageOverview(Widget canvas) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(
        ignoring: _showOverview,
        child: ExcludeFocus(
          excluding: _showOverview,
          child: ExcludeSemantics(excluding: _showOverview, child: canvas),
        ),
      ),
      if (_showOverview)
        PdfPageOverview(
          document: _document,
          pageCount: _pageCount,
          currentPage: _page,
          bookmarks: _reading.bookmarks,
          backLabel: widget.isDocumentReadPreview
              ? 'Back to reading view'
              : 'Back to document',
          onClose: () => setState(() => _showOverview = false),
          onPage: (page) {
            setState(() => _showOverview = false);
            _navigate(page);
          },
        ),
    ],
  );

  Widget _navigationPanel() => _directMode
      ? PdfEditObjectsPanel(
          objects: _pageObjects[_page] ?? const [],
          page: _page,
          loading: _objectsLoading.contains(_page),
          selected: _selectedPage == _page ? _selectedObject : null,
          onSelected: (object) => _selectPdfObject(_page, object),
          navigation: _readerNavigationPanel(),
        )
      : _readerNavigationPanel();

  Future<void> _jumpToPage() async {
    final page = await showDialog<int>(
      context: context,
      builder: (_) => _PdfPageDialog(page: _page, pageCount: _pageCount),
    );
    if (mounted && page != null) _navigate(page);
  }

  void _selectionActions(
    PdfViewerContextMenuBuilderParams selection,
    List<ContextMenuButtonItem> items,
  ) {
    final selectedText = selection.textSelectionDelegate;
    if (selection.contextMenuFor != PdfViewerPart.selectedText ||
        !selectedText.isCopyAllowed ||
        !selectedText.hasSelectedText) {
      return;
    }
    Future<String?> citedQuote() async {
      final ranges = await selectedText.getSelectedTextRanges();
      final showing = mounted && ModalRoute.of(context)?.isCurrent == true;
      return showing && !_importing && ranges.isNotEmpty
          ? pdfCitedQuote(ranges, widget.title)
          : null;
    }

    ContextMenuButtonItem action(String label, void Function(String) use) =>
        pdfQuoteMenuItem(label, citedQuote, selection, use);
    items.insert(
      0,
      action(
        'Send to #tag…',
        (quote) => sendPdfQuoteToTag(context, quote, title: widget.title),
      ),
    );
    if (_editHistory?.dirty == true || !widget.allowInsert) return;
    items.insert(
      0,
      action(
        'Add to Journal',
        (quote) => Navigator.of(context).pop<MobilePdfReviewResult>((
          saved: _saved,
          quote: quote,
          editableText: null,
        )),
      ),
    );
  }

  Future<void> _editInJournal() async {
    setState(() => _importing = true);
    try {
      final text = await _viewer.useDocument(extractPdfForJournal);
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          text == null) {
        return;
      }
      Navigator.of(context).pop<MobilePdfReviewResult>((
        saved: _saved,
        quote: null,
        editableText: text,
      ));
    } catch (error) {
      if (mounted) {
        final message = error is FormatException
            ? error.message
            : 'Could not read the text from this PDF.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _editDocument() async {
    if (_saving || _switchingView || widget.onEditDocument == null) return;
    setState(() => _switchingView = true);
    try {
      if (await widget.onEditDocument!(context, _reading) && mounted) _close();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open the editable document: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingView = false);
    }
  }

  void _close() => Navigator.of(context).pop<MobilePdfReviewResult>((
    saved: _saved,
    quote: null,
    editableText: null,
  ));

  bool get _canSaveCopy => _editHistory == null
      ? widget.onSaveCopy != null
      : widget.onSaveEditedCopy != null;

  Future<void> _saveCopy() async {
    final save = widget.onSaveCopy;
    if (!_canSaveCopy || _saving || _pdfBusy) {
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = _editHistory == null
          ? await save!()
          : await widget.onSaveEditedCopy!(
              await _editHistory!.current.readAsBytes(),
            );
      if (saved && mounted) {
        _saved = true;
        try {
          await _editHistory?.markSaved();
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'PDF copy saved. Could not update its draft status.',
                ),
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PDF copy saved.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save this PDF: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggleSearch() {
    _showOverview = false;
    if (_showSearch) _searcher?.resetTextSearch();
    setState(() {
      _showSearch = !_showSearch;
      if (_showSearch) _showPanel = true;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop = Platform.isMacOS && constraints.maxWidth >= 700;
      return Theme(
        data: Theme.of(context),
        child: Builder(
          builder: (context) => CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
                  widget.isDocumentReadPreview ? _editDocument : _saveCopy,
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () {
                if (_pageCount > 0 && !_showSearch) _toggleSearch();
              },
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (_showOverview) {
                  setState(() => _showOverview = false);
                } else if (_showSearch) {
                  _toggleSearch();
                }
              },
              const SingleActivator(
                LogicalKeyboardKey.digit0,
                meta: true,
              ): () =>
                  _fit(false),
            },
            child: PdfObjectKeyboardScope(
              focusNode: _pdfObjectFocus,
              autofocus: true,
              enabled: desktop && _directMode && !_pdfBusy && !_showOverview,
              onDelete: _deletePdfSelection,
              onScrollScreen: _scrollPdfScreen,
              onScrollHorizontal: _scrollPdfHorizontally,
              child: _workspace(context, constraints, desktop),
            ),
          ),
        ),
      );
    },
  );

  Widget _readingOptions() => PopupMenuButton<String>(
    tooltip: 'Reading options',
    onSelected: (value) {
      switch (value) {
        case 'fitPage':
          _fit(false);
        case 'fitWidth':
          _fit(true);
        case 'continuous':
          _changeLayout(PdfReadingLayout.continuous);
        case 'horizontal':
          _changeLayout(PdfReadingLayout.horizontal);
        case 'facing':
          _changeLayout(PdfReadingLayout.facing);
        case 'sourceDocument':
          _editDocument();
        case 'exportPdf':
          _saveCopy();
        case 'import':
          _editInJournal();
      }
    },
    itemBuilder: (_) => _readingOptionItems(),
  );

  List<PopupMenuEntry<String>> _readingOptionItems() => [
    const PopupMenuItem(value: 'fitPage', child: Text('Fit page')),
    const PopupMenuItem(value: 'fitWidth', child: Text('Fit width')),
    const PopupMenuDivider(),
    for (final layout in PdfReadingLayout.values)
      CheckedPopupMenuItem(
        value: layout.name,
        checked: _reading.layout == layout,
        child: Text(switch (layout) {
          PdfReadingLayout.continuous => 'Vertical scrolling',
          PdfReadingLayout.horizontal => 'Horizontal scrolling',
          PdfReadingLayout.facing => 'Two-page view',
        }),
      ),
    if (widget.onEditDocument != null) ...[
      const PopupMenuDivider(),
      PopupMenuItem(
        value: 'sourceDocument',
        enabled: !_pdfBusy && !_saving && _editHistory?.dirty != true,
        child: Text(
          widget.isDocumentReadPreview ? 'Edit document' : 'Back to document',
        ),
      ),
    ],
    if (widget.isDocumentReadPreview && widget.onSaveCopy != null) ...[
      const PopupMenuItem(value: 'exportPdf', child: Text('Export PDF…')),
    ],
    if (widget.allowEdit && _canCopy) ...[
      const PopupMenuDivider(),
      const PopupMenuItem(
        value: 'import',
        child: Text('Import text into a new note…'),
      ),
    ],
  ];

  Widget _workspace(
    BuildContext context,
    BoxConstraints constraints,
    bool desktop,
  ) {
    _wide = constraints.maxWidth >= 700;
    final searcher = _searcher;
    return PopScope<MobilePdfReviewResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_saving) unawaited(_requestClose());
      },
      child: Scaffold(
        key: _scaffold,
        drawer: _wide
            ? null
            : Drawer(child: SafeArea(child: _navigationPanel())),
        appBar: _pdfAppBar(context, desktop),
        body: _withPageOverview(
          Column(
            children: [
              if (desktop && !widget.isDocumentReadPreview) _pdfModeBar(),
              if (desktop && _directMode) _pdfEditBar(),
              if (_pdfBusy) const LinearProgressIndicator(),
              if (desktop)
                PdfDesktopToolbar(
                  controller: _viewer,
                  page: _page,
                  pageCount: _pageCount,
                  layout: _reading.layout,
                  onPage: _jumpToPage,
                  onScroll: _scrollPdfScreen,
                  onScrollHorizontal: _scrollPdfHorizontally,
                  onPrevious: _page <= 1
                      ? null
                      : () => _navigate(
                          pdfTurnPage(
                            _page,
                            _pageCount,
                            _reading.layout == PdfReadingLayout.facing,
                            false,
                          ),
                        ),
                  onNext: _page >= _pageCount
                      ? null
                      : () => _navigate(
                          pdfTurnPage(
                            _page,
                            _pageCount,
                            _reading.layout == PdfReadingLayout.facing,
                            true,
                          ),
                        ),
                  onBack: _back.isEmpty ? null : () => _history(true),
                  onForward: _forward.isEmpty ? null : () => _history(false),
                  onFit: _fit,
                  onLayout: _changeLayout,
                ),
              if (_showSearch && searcher != null)
                _PdfSearchBar(searcher: searcher),
              if (_importing)
                const LinearProgressIndicator(
                  semanticsLabel: 'Reading PDF text',
                ),
              Expanded(
                child: Row(
                  children: [
                    if (_wide && _showPanel)
                      Container(
                        width: desktop ? 224 : 245,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          border: Border(
                            right: BorderSide(
                              color: Theme.of(context).dividerColor,
                            ),
                          ),
                        ),
                        child: _navigationPanel(),
                      ),
                    Expanded(child: _pdfCanvas(desktop)),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: desktop
            ? Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.isExportPreview
                          ? Icons.visibility_outlined
                          : Icons.description_outlined,
                      size: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _pdfDocumentStatus,
                      style: const TextStyle(fontSize: 11),
                    ),
                    const Spacer(),
                    Text(
                      _pageCount == 0
                          ? 'Opening…'
                          : 'Page $_page of $_pageCount',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              )
            : SafeArea(
                top: false,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      tooltip: 'Previous page',
                      onPressed: _page <= 1 || _importing
                          ? null
                          : () => _navigate(
                              _reading.layout == PdfReadingLayout.facing
                                  ? (_page <= 3 ? 1 : ((_page - 2) ~/ 2) * 2)
                                  : _page - 1,
                            ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        fixedSize: const Size(72, 48),
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: _pageCount == 0 || _importing
                          ? null
                          : _jumpToPage,
                      child: Text(
                        _pageCount == 0 ? 'Opening…' : '$_page / $_pageCount',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        semanticsLabel:
                            'Go to page, page $_page of $_pageCount',
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      tooltip: 'Next page',
                      onPressed: _page >= _pageCount || _importing
                          ? null
                          : () => _navigate(
                              _reading.layout == PdfReadingLayout.facing
                                  ? (_page == 1
                                            ? 2
                                            : 2 + (((_page - 2) ~/ 2) + 1) * 2)
                                        .clamp(1, _pageCount)
                                  : _page + 1,
                            ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Zoom out',
                      icon: const Icon(Icons.remove),
                      onPressed: _pageCount == 0
                          ? null
                          : () => _viewer.zoomDown(),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: _pageCount == 0 ? null : () => _fit(true),
                      child: Text(
                        constraints.maxWidth < 500 ? 'Fit' : 'Fit width',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Zoom in',
                      icon: const Icon(Icons.add),
                      onPressed: _pageCount == 0
                          ? null
                          : () => _viewer.zoomUp(),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _PdfSearchBar extends StatelessWidget {
  const _PdfSearchBar({required this.searcher});

  final PdfTextSearcher searcher;

  Future<void> _goToMatch(int index) async {
    await searcher.goToMatchOfIndex(index);
    searcher.notifyListeners();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: searcher,
    builder: (context, _) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: 'Find in PDF'),
              onChanged: (value) => searcher.startTextSearch(value.trim()),
              onSubmitted: (value) => searcher.startTextSearch(
                value.trim(),
                searchImmediately: true,
              ),
            ),
          ),
          if (searcher.isSearching)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (searcher.pattern != null)
            Text(
              searcher.matches.isEmpty
                  ? 'No matches'
                  : '${(searcher.currentIndex ?? 0) + 1}/${searcher.matches.length}',
            ),
          IconButton(
            tooltip: 'Previous match',
            onPressed: (searcher.currentIndex ?? 0) <= 0
                ? null
                : () => _goToMatch((searcher.currentIndex ?? 0) - 1),
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            tooltip: 'Next match',
            onPressed:
                (searcher.currentIndex ?? 0) + 1 >= searcher.matches.length
                ? null
                : () => _goToMatch((searcher.currentIndex ?? 0) + 1),
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
    ),
  );
}

class _PdfPageDialog extends StatefulWidget {
  const _PdfPageDialog({required this.page, required this.pageCount});

  final int page;
  final int pageCount;

  @override
  State<_PdfPageDialog> createState() => _PdfPageDialogState();
}

class _PdfPageDialogState extends State<_PdfPageDialog> {
  late int? _page = widget.page;
  late final _entry = TextEditingController(text: '${widget.page}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.page}'.length,
    );

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Go to page'),
    content: TextFormField(
      controller: _entry,
      autofocus: true,
      keyboardType: TextInputType.number,
      onFieldSubmitted: (_) {
        if (_page != null) Navigator.pop(context, _page);
      },
      decoration: InputDecoration(labelText: 'Page 1 to ${widget.pageCount}'),
      onChanged: (value) => setState(() {
        final page = int.tryParse(value.trim());
        _page = page != null && page >= 1 && page <= widget.pageCount
            ? page
            : null;
      }),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _page == null ? null : () => Navigator.pop(context, _page),
        child: const Text('Go'),
      ),
    ],
  );
}
