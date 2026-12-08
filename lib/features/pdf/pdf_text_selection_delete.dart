part of 'pdf_object_edit.dart';

/// Resolve selected glyphs to their native text owners before changing content.
/// All mutations operate on the installer's private working document/revision.
class _PdfTextSelectionDeletion {
  _PdfTextSelectionDeletion(this.page);
  final _EditPage page;
  native.PDFium get api => page.api;

  void apply(List<PdfRect> regions, String expected) {
    final textPage = api.FPDFText_LoadPage(page.page);
    if (textPage == nullptr) {
      throw const FormatException('Could not read the selected PDF text.');
    }
    late List<_PdfTextDeletionRun> changes;
    try {
      changes = _collect(
        textPage,
        regions,
      ).where((run) => run.removed.isNotEmpty).toList();
      final removed = changes.map((run) => run.removed.toString()).join();
      if (changes.isEmpty ||
          _glyphSignature(removed) != _glyphSignature(expected)) {
        throw const FormatException(
          'The PDF text no longer matches this selection. Select the text again.',
        );
      }
      for (final run in changes) {
        if (run.kept.toString().trim().isNotEmpty &&
            page.textOf(run.object) != run.original.toString()) {
          throw const FormatException(
            'This PDF text encoding cannot safely delete part of this line.',
          );
        }
      }
    } finally {
      api.FPDFText_ClosePage(textPage);
    }
    for (final run in changes) {
      _applyRun(run);
    }
  }

  Iterable<_PdfTextDeletionRun> _collect(
    native.FPDF_TEXTPAGE textPage,
    List<PdfRect> regions,
  ) {
    final owners = <int>{
      for (var i = 0; i < api.FPDFPage_CountObjects(page.page); i++)
        api.FPDFPage_GetObject(page.page, i).address,
    };
    final runs = <int, _PdfTextDeletionRun>{};
    for (var i = 0; i < api.FPDFText_CountChars(textPage); i++) {
      final object = api.FPDFText_GetTextObject(textPage, i);
      if (object == nullptr) continue; // Generated line/word separators.
      final box = _charBox(textPage, i);
      final selected =
          box != null &&
          regions.any(
            (area) =>
                area.isNotEmpty && area.containsPoint(box.center, margin: .01),
          );
      if (!owners.contains(object.address)) {
        if (selected) {
          throw const FormatException(
            'Text inside grouped PDF content cannot be deleted separately.',
          );
        }
        continue;
      }
      final run = runs.putIfAbsent(
        object.address,
        () => _PdfTextDeletionRun(object),
      );
      run.add(api.FPDFText_GetUnicode(textPage, i), selected);
    }
    return runs.values;
  }

  PdfRect? _charBox(native.FPDF_TEXTPAGE textPage, int index) {
    final values = page.arena<Double>(4);
    if (api.FPDFText_GetCharBox(
          textPage,
          index,
          values,
          values + 1,
          values + 2,
          values + 3,
        ) ==
        0) {
      return null;
    }
    return PdfRect(
      values[0] - page.left,
      values[3] - page.bottom,
      values[1] - page.left,
      values[2] - page.bottom,
    );
  }

  void _applyRun(_PdfTextDeletionRun run) {
    final remaining = run.kept.toString();
    if (remaining.trim().isEmpty) {
      if (api.FPDFPage_RemoveObject(page.page, run.object) == 0) {
        throw const FormatException('Could not delete the selected PDF text.');
      }
      api.FPDFPageObj_Destroy(run.object);
      return;
    }
    if (api.FPDFText_SetText(
              run.object,
              remaining.toNativeUtf16(allocator: page.arena).cast(),
            ) ==
            0 ||
        page.textOf(run.object) != remaining) {
      throw const FormatException(
        'The embedded font cannot safely preserve the remaining text.',
      );
    }
  }
}

class _PdfTextDeletionRun {
  _PdfTextDeletionRun(this.object);
  final native.FPDF_PAGEOBJECT object;
  final original = StringBuffer(),
      kept = StringBuffer(),
      removed = StringBuffer();
  void add(int codePoint, bool selected) {
    final text = String.fromCharCode(codePoint);
    original.write(text);
    (selected ? removed : kept).write(text);
  }
}

String _glyphSignature(String text) {
  final codes = text.replaceAll(RegExp(r'\s+'), '').runes.toList()..sort();
  return codes.join(',');
}
