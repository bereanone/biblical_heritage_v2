import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records an explicit source selection or export, never guesses from titles.
class PdfSourceDocumentStore {
  static String _key(String path) =>
      'pdf_source_document_v1_${sha256.convert(utf8.encode(path))}';
  static Future<String?> load(String path) async =>
      (await SharedPreferences.getInstance()).getString(_key(path));
  static Future<void> link(String path, String documentId) async {
    if (!await (await SharedPreferences.getInstance()).setString(
      _key(path),
      documentId,
    )) {
      throw StateError('Could not remember this PDF’s editable source.');
    }
  }
}
