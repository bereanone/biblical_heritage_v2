part of 'mobile_pdf_review.dart';

extension _PdfDocumentSession on _MobilePdfReviewState {
  Future<void> _loadPdfWorkspace() async {
    await _loadSettings();
    PdfEditHistory? restored;
    try {
      if (!Platform.isMacOS || widget.isExportPreview) return;
      final root = await getApplicationSupportDirectory();
      restored = await PdfEditHistory.restoreExisting(
        widget.file,
        Directory('${root.path}/PdfEditDrafts'),
        widget.readingIdentity ?? widget.file.path,
      );
    } catch (error) {
      if (mounted) _editError(error);
    } finally {
      if (mounted) _finishPdfOpening(restored);
    }
  }

  Future<void> _loadSettings() async {
    if (!widget.rememberReadingPosition) return;
    try {
      _reading = await _store.load();
    } catch (_) {}
  }

  String get _pdfDocumentStatus {
    if (widget.isDocumentReadPreview) {
      final source = widget.sourceDocumentName ?? 'Journal document';
      return 'Reading preview · $source remains editable';
    }
    if (widget.isExportPreview) return 'PDF export preview';
    final history = _editHistory;
    if (history == null) return 'Original PDF';
    if (history.dirty) return 'Unsaved PDF draft';
    if (_saved || history.savedRevision != 0) return 'Saved PDF copy';
    return 'Original PDF';
  }
}
