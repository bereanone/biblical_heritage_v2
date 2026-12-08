import 'dart:convert';
import 'dart:typed_data';

/// A copied picture group arrives from the editor as HTML holding one
/// flattened PNG data URL. Returns that PNG's bytes so the clipboard can carry
/// a real image, or null when [html] is not a group copy.
Uint8List? journalGroupCopyPng(String html) {
  if (!RegExp(r'''data-journal-group-copy=["']1["']''').hasMatch(html)) {
    return null;
  }
  final match = RegExp(
    r'''src=["']data:image/png;base64,([A-Za-z0-9+/=\s]+)["']''',
  ).firstMatch(html);
  if (match == null) return null;
  try {
    final bytes = base64Decode(match.group(1)!.replaceAll(RegExp(r'\s'), ''));
    return bytes.isEmpty ? null : bytes;
  } on FormatException {
    return null;
  }
}
