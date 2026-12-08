import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as native;
import 'package:pdfrx_engine/pdfrx_engine.dart';

part 'pdf_edit_fonts.dart';
part 'pdf_text_selection_delete.dart';

enum PdfObjectKind { text, image, group }

class PdfEditableObject {
  const PdfEditableObject({
    required this.index,
    required this.kind,
    required this.bounds,
    this.text = '',
    this.font = '',
    this.fontSize = 12,
    this.color = 0xff000000,
  });
  final int index;
  final PdfObjectKind kind;
  final PdfRect bounds;
  final String text, font;
  final double fontSize;
  final int color;
  String get label => switch (kind) {
    PdfObjectKind.text => text.trim().isEmpty ? 'Text' : text.trim(),
    PdfObjectKind.image => 'Image',
    PdfObjectKind.group => 'Grouped page content',
  };
}

class PdfTextEdit {
  const PdfTextEdit({
    required this.text,
    this.font = 'Original font',
    this.size = 12,
    this.bold = false,
    this.italic = false,
    this.color = 0xff000000,
  });
  final String text, font;
  final double size;
  final bool bold, italic;
  final int color;
}

/// Native work stays on pdfrx's existing worker so its font callbacks always
/// execute in their owning isolate. Callers retain the document until completion.
class PdfObjectEditor {
  PdfObjectEditor({this.libraryPath});
  final String? libraryPath;
  native.PDFium? _workerApi;
  native.PDFium get api => _workerApi ??= native.PDFium(
    libraryPath == null
        ? DynamicLibrary.process()
        : DynamicLibrary.open(libraryPath!),
  );

  Future<bool> canModify(PdfDocument document) => _page(
    document,
    1,
    (page) => (page.api.FPDF_GetDocPermissions(page.document) & 8) != 0,
  );

  Future<T> _page<T>(
    PdfDocument document,
    int number,
    T Function(_EditPage) action, {
    bool modify = false,
  }) async {
    if (number < 1 || number > document.pages.length) {
      throw const FormatException('Page is outside this PDF.');
    }
    final address = await document.useNativeDocumentHandle((handle) => handle);
    final result = await PdfrxEntryFunctions.instance.compute((int handle) {
      try {
        return (
          value: using<T>((arena) {
            final doc = native.FPDF_DOCUMENT.fromAddress(handle);
            if (modify && (api.FPDF_GetDocPermissions(doc) & 8) == 0) {
              throw const FormatException(
                'This PDF does not permit changes to page content.',
              );
            }
            final page = api.FPDF_LoadPage(doc, number - 1);
            if (page == nullptr) {
              throw const FormatException('Could not load this PDF page.');
            }
            try {
              final bbox = arena<native.FS_RECTF>();
              if (api.FPDF_GetPageBoundingBox(page, bbox) == 0) {
                throw const FormatException('Could not read page dimensions.');
              }
              final context = _EditPage(
                api,
                arena,
                doc,
                page,
                bbox.ref.left,
                bbox.ref.bottom,
              );
              final result = action(context);
              if (modify && api.FPDFPage_GenerateContent(page) == 0) {
                throw const FormatException(
                  'Could not rebuild the edited PDF page.',
                );
              }
              return result;
            } finally {
              api.FPDF_ClosePage(page);
            }
          }),
          error: null as String?,
        );
      } catch (error) {
        // Do not throw out of the worker callback: that would terminate the
        // renderer's isolate. Return failures and surface them on the caller.
        return (
          value: null as T?,
          error: error is FormatException ? error.message : error.toString(),
        );
      }
    }, address);
    if (result.error != null) throw FormatException(result.error!);
    return result.value as T;
  }

  Future<List<PdfEditableObject>> objects(
    PdfDocument document,
    int number,
  ) => _page(document, number, (p) {
    final objects = <PdfEditableObject>[];
    final textPage = api.FPDFText_LoadPage(p.page);
    try {
      for (var index = 0; index < api.FPDFPage_CountObjects(p.page); index++) {
        final object = api.FPDFPage_GetObject(p.page, index);
        final type = api.FPDFPageObj_GetType(object);
        final kind = switch (type) {
          1 => PdfObjectKind.text,
          3 => PdfObjectKind.image,
          5 => PdfObjectKind.group,
          _ => null,
        };
        if (kind == null) continue;
        final bounds = p.bounds(object);
        if (bounds == null || bounds.isEmpty) continue;
        var text = '', font = '';
        var size = 12.0, color = 0xff000000;
        if (kind == PdfObjectKind.text) {
          final length = api.FPDFTextObj_GetText(object, textPage, nullptr, 0);
          if (length > 2) {
            final buffer = p.arena.allocate<Uint16>(length);
            api.FPDFTextObj_GetText(object, textPage, buffer.cast(), length);
            text = buffer.cast<Utf16>().toDartString();
          }
          final fontHandle = api.FPDFTextObj_GetFont(object);
          final lengthName = api.FPDFFont_GetBaseFontName(
            fontHandle,
            nullptr,
            0,
          );
          if (lengthName > 1) {
            final buffer = p.arena<Char>(lengthName);
            api.FPDFFont_GetBaseFontName(fontHandle, buffer, lengthName);
            font = buffer.cast<Utf8>().toDartString();
          }
          final fontSize = p.arena<Float>();
          api.FPDFTextObj_GetFontSize(object, fontSize);
          final matrix = p.matrix(object);
          size =
              fontSize.value *
              math.sqrt(
                matrix.ref.c * matrix.ref.c + matrix.ref.d * matrix.ref.d,
              );
          final rgba = p.arena<UnsignedInt>(4);
          if (api.FPDFPageObj_GetFillColor(
                object,
                rgba,
                rgba + 1,
                rgba + 2,
                rgba + 3,
              ) !=
              0) {
            color =
                (rgba[3] << 24) | (rgba[0] << 16) | (rgba[1] << 8) | rgba[2];
          }
        }
        objects.add(
          PdfEditableObject(
            index: index,
            kind: kind,
            bounds: bounds,
            text: text,
            font: font,
            fontSize: size,
            color: color,
          ),
        );
      }
      return objects;
    } finally {
      api.FPDFText_ClosePage(textPage);
    }
  });

  Future<void> deleteTextSelection(
    PdfDocument document,
    List<PdfPageTextRange> ranges,
  ) async {
    for (final range in ranges) {
      if (range.text.trim().isEmpty) continue;
      final regions = range.pageText.charRects.sublist(range.start, range.end);
      final expected = range.text;
      await _page(
        document,
        range.pageNumber,
        (page) => _PdfTextSelectionDeletion(page).apply(regions, expected),
        modify: true,
      );
    }
  }

  Future<void> replaceText(
    PdfDocument document,
    int number,
    PdfEditableObject selected,
    PdfTextEdit edit,
  ) async {
    // Clearing an existing line removes its native PDF object.
    if (edit.text.trim().isEmpty) {
      await delete(document, number, selected);
      return;
    }
    if (edit.text.contains('\n') || edit.text.contains('\r')) {
      throw const FormatException(
        'Edit one PDF text line at a time. Use Add text for multiple lines.',
      );
    }
    if (!edit.size.isFinite || edit.size < 1 || edit.size > 500) {
      throw const FormatException('Choose a font size from 1 to 500 points.');
    }
    final fontData = edit.font == 'Original font'
        ? null
        : await _pdfEditFontData(edit);
    await _page(document, number, (p) {
      final object = p.object(selected.index);
      if (api.FPDFPageObj_GetType(object) != 1) {
        throw const FormatException('Select a text object to edit.');
      }
      final matrix = p.matrix(object);
      final scale = math.sqrt(
        matrix.ref.c * matrix.ref.c + matrix.ref.d * matrix.ref.d,
      );
      if (scale < .000001) {
        throw const FormatException('This text has an unsupported transform.');
      }
      if (fontData == null) {
        if (api.FPDFText_SetText(
              object,
              edit.text.toNativeUtf16(allocator: p.arena).cast(),
            ) ==
            0) {
          throw const FormatException(
            'This embedded font cannot encode the new text. Choose another font.',
          );
        }
        if (p.textOf(object) != edit.text) {
          throw const FormatException(
            'The embedded font cannot represent all of these characters. Choose Arial, Georgia, Times New Roman or Courier New.',
          );
        }
        final ratio = edit.size / selected.fontSize;
        matrix.ref.a *= ratio;
        matrix.ref.b *= ratio;
        matrix.ref.c *= ratio;
        matrix.ref.d *= ratio;
        p.setMatrix(object, matrix);
        p.setColor(object, edit.color);
      } else {
        final replacement = p.newText(edit.text, edit, fontData);
        matrix.ref.a /= scale;
        matrix.ref.b /= scale;
        matrix.ref.c /= scale;
        matrix.ref.d /= scale;
        p.setMatrix(replacement, matrix);
        // Match rendering mode for filled/stroked text when changing its font.
        api.FPDFTextObj_SetTextRenderMode(
          replacement,
          api.FPDFTextObj_GetTextRenderMode(object),
        );
        if (api.FPDFPage_RemoveObject(p.page, object) == 0) {
          api.FPDFPageObj_Destroy(replacement);
          throw const FormatException('Could not replace this text object.');
        }
        api.FPDFPageObj_Destroy(object);
        if (api.FPDFPage_InsertObjectAtIndex(
              p.page,
              replacement,
              selected.index,
            ) ==
            0) {
          api.FPDFPageObj_Destroy(replacement);
          throw const FormatException(
            'Could not keep the text in its original drawing order.',
          );
        }
      }
    }, modify: true);
  }

  Future<void> addText(
    PdfDocument document,
    int number,
    PdfRect area,
    PdfTextEdit edit,
  ) async {
    if (edit.text.trim().isEmpty) {
      throw const FormatException('Enter some text.');
    }
    final data = await _pdfEditFontData(edit);
    final pageInfo = _EditGeometry.fromPage(document.pages[number - 1]);
    await _page(document, number, (p) {
      final display = area.rotate(pageInfo.rotation.index, pageInfo);
      var baseline = display.top - edit.size;
      for (final line in edit.text.replaceAll('\r\n', '\n').split('\n')) {
        if (line.isNotEmpty) {
          final object = p.newText(line, edit, data);
          p.upright(object, pageInfo, PdfPoint(display.left, baseline), 1, 1);
          api.FPDFPage_InsertObject(p.page, object);
        }
        baseline -= edit.size * 1.25;
      }
    }, modify: true);
  }

  Future<void> transform(
    PdfDocument document,
    int number,
    PdfEditableObject object,
    PdfRect area,
  ) => _page(document, number, (p) {
    if (area.width < .5 ||
        area.height < .5 ||
        !area.width.isFinite ||
        !area.height.isFinite) {
      throw const FormatException(
        'The object must have a positive width and height.',
      );
    }
    final sx = area.width / object.bounds.width,
        sy = area.height / object.bounds.height;
    api.FPDFPageObj_Transform(
      p.object(object.index),
      sx,
      0,
      0,
      sy,
      area.left + p.left - (object.bounds.left + p.left) * sx,
      area.bottom + p.bottom - (object.bounds.bottom + p.bottom) * sy,
    );
  }, modify: true);

  Future<void> delete(
    PdfDocument document,
    int number,
    PdfEditableObject object,
  ) => _page(document, number, (p) {
    final target = p.object(object.index);
    if (api.FPDFPage_RemoveObject(p.page, target) == 0) {
      throw const FormatException('Could not remove this object.');
    }
    api.FPDFPageObj_Destroy(target);
  }, modify: true);

  Future<void> image(
    PdfDocument document,
    int number,
    PdfRect area,
    Uint8List bgra,
    int width,
    int height, {
    PdfEditableObject? replacing,
  }) {
    final pageInfo = _EditGeometry.fromPage(document.pages[number - 1]);
    return _page(document, number, (p) {
      if (width < 1 ||
          height < 1 ||
          width * height > 64000000 ||
          bgra.length != width * height * 4) {
        throw const FormatException('Could not use this image size.');
      }
      final memory = p.arena<Uint8>(bgra.length)
        ..asTypedList(bgra.length).setAll(0, bgra);
      final bitmap = api.FPDFBitmap_CreateEx(
        width,
        height,
        4,
        memory.cast(),
        width * 4,
      );
      if (bitmap == nullptr) {
        throw const FormatException('Could not decode this image.');
      }
      final object = replacing == null
          ? api.FPDFPageObj_NewImageObj(p.document)
          : p.object(replacing.index);
      if (object == nullptr || api.FPDFPageObj_GetType(object) != 3) {
        throw const FormatException('Select an image to replace.');
      }
      try {
        final pages = p.arena<native.FPDF_PAGE>()..value = p.page;
        if (api.FPDFImageObj_SetBitmap(pages, 1, object, bitmap) == 0) {
          throw const FormatException('Could not insert this image.');
        }
        if (replacing == null) {
          final display = area.rotate(pageInfo.rotation.index, pageInfo);
          p.upright(
            object,
            pageInfo,
            PdfPoint(display.left, display.bottom),
            display.width,
            display.height,
          );
          api.FPDFPage_InsertObject(p.page, object);
        }
      } finally {
        api.FPDFBitmap_Destroy(bitmap);
      }
    }, modify: true);
  }
}

class _EditPage {
  _EditPage(
    this.api,
    this.arena,
    this.document,
    this.page,
    this.left,
    this.bottom,
  );
  final native.PDFium api;
  final Arena arena;
  final native.FPDF_DOCUMENT document;
  final native.FPDF_PAGE page;
  final double left, bottom;
  native.FPDF_PAGEOBJECT object(int index) {
    if (index < 0 || index >= api.FPDFPage_CountObjects(page)) {
      throw const FormatException(
        'The selected object has changed. Select it again.',
      );
    }
    return api.FPDFPage_GetObject(page, index);
  }

  Pointer<native.FS_MATRIX> matrix(native.FPDF_PAGEOBJECT object) {
    final result = arena<native.FS_MATRIX>();
    if (api.FPDFPageObj_GetMatrix(object, result) == 0) {
      throw const FormatException('Could not read this object’s placement.');
    }
    return result;
  }

  void upright(
    native.FPDF_PAGEOBJECT object,
    PdfPage info,
    PdfPoint displayOrigin,
    double width,
    double height,
  ) {
    final origin = displayOrigin.rotateReverse(info.rotation.index, info);
    final values = switch (info.rotation.index) {
      1 => [0.0, width, -height, 0.0],
      2 => [-width, 0.0, 0.0, -height],
      3 => [0.0, -width, height, 0.0],
      _ => [width, 0.0, 0.0, height],
    };
    api.FPDFPageObj_Transform(
      object,
      values[0],
      values[1],
      values[2],
      values[3],
      origin.x + left,
      origin.y + bottom,
    );
  }

  void setMatrix(
    native.FPDF_PAGEOBJECT object,
    Pointer<native.FS_MATRIX> matrix,
  ) {
    if (api.FPDFPageObj_SetMatrix(object, matrix) == 0) {
      throw const FormatException('Could not position the PDF object.');
    }
  }

  PdfRect? bounds(native.FPDF_PAGEOBJECT object) {
    final values = arena<Float>(4);
    if (api.FPDFPageObj_GetBounds(
          object,
          values,
          values + 1,
          values + 2,
          values + 3,
        ) ==
        0) {
      return null;
    }
    return PdfRect(
      values[0] - left,
      values[3] - bottom,
      values[2] - left,
      values[1] - bottom,
    );
  }

  String textOf(native.FPDF_PAGEOBJECT object) {
    final textPage = api.FPDFText_LoadPage(page);
    try {
      final length = api.FPDFTextObj_GetText(object, textPage, nullptr, 0);
      if (length <= 2) return '';
      final buffer = arena.allocate<Uint16>(length);
      api.FPDFTextObj_GetText(object, textPage, buffer.cast(), length);
      return buffer.cast<Utf16>().toDartString();
    } finally {
      api.FPDFText_ClosePage(textPage);
    }
  }

  void setColor(native.FPDF_PAGEOBJECT object, int color) {
    if (api.FPDFPageObj_SetFillColor(
          object,
          (color >> 16) & 255,
          (color >> 8) & 255,
          color & 255,
          (color >> 24) & 255,
        ) ==
        0) {
      throw const FormatException('Could not set the text color.');
    }
  }

  native.FPDF_PAGEOBJECT newText(
    String text,
    PdfTextEdit edit,
    Uint8List fontData,
  ) {
    final buffer = arena<Uint8>(fontData.length)
      ..asTypedList(fontData.length).setAll(0, fontData);
    final font = api.FPDFText_LoadFont(document, buffer, fontData.length, 2, 1);
    if (font == nullptr) {
      throw const FormatException('Could not load the chosen font.');
    }
    try {
      final object = api.FPDFPageObj_CreateTextObj(document, font, edit.size);
      if (object == nullptr) {
        throw const FormatException('Could not create PDF text.');
      }
      if (api.FPDFText_SetText(
            object,
            text.toNativeUtf16(allocator: arena).cast(),
          ) ==
          0) {
        api.FPDFPageObj_Destroy(object);
        throw const FormatException('The font could not encode this text.');
      }
      setColor(object, edit.color);
      return object;
    } finally {
      api.FPDFFont_Close(font);
    }
  }
}

// Transfer only immutable page geometry into the worker, never a live document,
// stream controller or rendering callback captured through a PdfPage instance.
class _EditGeometry implements PdfPage {
  _EditGeometry.fromPage(PdfPage page)
    : width = page.width,
      height = page.height,
      rotation = page.rotation;
  @override
  final double width, height;
  @override
  final PdfPageRotation rotation;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
