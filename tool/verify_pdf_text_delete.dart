import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pdfrx_engine/pdfrx_engine.dart';
import 'package:pdfrx_engine/src/native/worker.dart';
import '../lib/features/pdf/pdf_object_edit.dart';
import '../lib/features/pdf/pdf_edit_history.dart';

void check(bool value, String message) { if (!value) throw StateError(message); }

// Native regression against the public en_1MR title-page fixture (page 3).
// Arguments: PDFium library path, original fixture PDF, temporary output folder.
// The original is read-only and checked unchanged; failed private copies are discarded.
Future<void> main(List<String> args) async {
  final timeout = Timer(const Duration(seconds: 90), () => exit(2));
  Pdfrx.pdfiumModulePath = args[0];
  Pdfrx.getCacheDirectory = () => Directory.systemTemp.path;
  await BackgroundWorker.compute((path) { Pdfrx.pdfiumModulePath = path; return true; }, args[0]);
  final original = File(args[1]);
  final originalHash = sha256.convert(await original.readAsBytes()).toString();
  final output = Directory(args[2]); await output.create(recursive: true);
  final editor = PdfObjectEditor(libraryPath: args[0]);
  final results = <String, Object>{};
  for (final name in ['two_lines', 'partial_digits']) {
    final doc = await PdfDocument.openFile(original.path);
    final before = await editor.objects(doc, 3);
    final text = await doc.pages[2].loadStructuredText();
    final start = switch (name) {
      'two_lines' => text.fullText.indexOf('Copyright'),
      'partial_digits' => text.fullText.indexOf('1981') + 1,
      _ => text.fullText.indexOf('©'),
    };
    final end = switch (name) {
      'two_lines' => text.fullText.length,
      'partial_digits' => start + 2,
      _ => start + 1,
    };
    check(start >= 0, 'Fixture selection missing: $name');
    final range = PdfPageTextRange(pageText: text, start: start, end: end);
    await editor.deleteTextSelection(doc, [range]);
    await File('${output.path}/debug_$name.pdf').writeAsBytes(await doc.encodePdf());
    final validation = await PdfDocument.openData(await doc.encodePdf());
    final after = await editor.objects(validation, 3);
    await validation.dispose();
    print('$name BEFORE: ${before.map((o)=>o.text).toList()} AFTER: ${after.map((o)=>o.text).toList()}');
    final removed = name == 'two_lines'
        ? before.where((object) => object.text.startsWith('Copyright') || object.text.contains('Estate')).toList()
        : before.where((object) => object.text.contains(name == 'partial_digits' ? '1981' : '©')).toList();
    for (final object in before.where((object) => !removed.contains(object))) {
      final retained = after.singleWhere((value) => value.text == object.text && value.kind == object.kind);
      check(retained.bounds == object.bounds && retained.font == object.font &&
        (retained.fontSize - object.fontSize).abs() < .001 && retained.color == object.color,
        'Unselected text/style/placement changed: ${object.text}');
    }
    if (name == 'two_lines') {
      check(after.length == before.length - 2, 'Both complete lines were not removed');
    } else {
      final expected = removed.single.text.replaceFirst(name == 'partial_digits' ? '98' : '©', '');
      final retained = after.singleWhere((object) => object.text == expected);
      check(retained.font == removed.single.font &&
        (retained.fontSize - removed.single.fontSize).abs() < .001,
        'Partial delete changed the font or size');
      check(after.length == before.length, 'Partial delete removed the whole line');
    }
    final history = await PdfEditHistory.open(original, Directory('${output.path}/drafts'), name);
    await history.commit(await doc.encodePdf());
    final saved = File('${output.path}/$name.pdf');
    await history.current.copy(saved.path);
    await doc.dispose();
    final reopened = await PdfDocument.openFile(saved.path);
    check((await editor.objects(reopened, 3)).map((object) => object.text).join('\n') ==
      after.map((object) => object.text).join('\n'), 'Deletion did not survive save/reopen');
    await reopened.dispose();
    await history.undo();
    check(sha256.convert(await history.current.readAsBytes()).toString() == originalHash,
      'Undo did not restore the exact original PDF');
    await history.redo();
    check(sha256.convert(await history.current.readAsBytes()).toString() ==
      sha256.convert(await saved.readAsBytes()).toString(), 'Redo did not restore the edited PDF');
    results[name] = {'save_reopen': true, 'undo_redo': true, 'unselected_objects_preserved': true};
  }
  // A stale/mismatched text selection must fail before any native object changes.
  final doc = await PdfDocument.openFile(original.path);
  final before = (await editor.objects(doc, 3)).map((object) => object.text).toList();
  final text = await doc.pages[2].loadStructuredText();
  final start = text.fullText.indexOf('1981');
  final stale = PdfPageText(pageNumber: 3, fullText: 'WRONG',
    charRects: text.charRects.sublist(start, start + 4), fragments: const []);
  var rejected = false;
  try { await editor.deleteTextSelection(doc, [PdfPageTextRange(pageText: stale, start: 0, end: 4)]); }
  on FormatException { rejected = true; }
  check(rejected, 'Stale selection was not rejected');
  check(jsonEncode((await editor.objects(doc, 3)).map((object) => object.text).toList()) == jsonEncode(before),
    'Rejected selection changed the document');
  await doc.dispose();
  check(sha256.convert(await original.readAsBytes()).toString() == originalHash, 'Original PDF changed');
  results['stale_selection_rejected_without_changes'] = true;
  // An embedded font without a space glyph must reject partial line replacement.
  final unsupported = await PdfDocument.openFile(original.path);
  final unsupportedText = await unsupported.pages[2].loadStructuredText();
  final symbol = unsupportedText.fullText.indexOf('©');
  var fontRejected = false;
  try {
    await editor.deleteTextSelection(unsupported, [PdfPageTextRange(
      pageText: unsupportedText, start: symbol, end: symbol + 1)]);
  } on FormatException { fontRejected = true; }
  check(fontRejected, 'Unsupported embedded-font edit was not safely rejected');
  await unsupported.dispose(); // Private failed working copy must never be committed.
  results['unsupported_embedded_font_rejected'] = true;
  results['original_pdf_unchanged'] = originalHash;
  await File('${output.path}/receipt.json').writeAsString(const JsonEncoder.withIndent('  ').convert(results));
  print(jsonEncode(results));
  await PdfrxEntryFunctions.instance.stopBackgroundWorker(); timeout.cancel();
}
