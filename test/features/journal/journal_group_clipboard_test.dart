import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/data/journal_group_clipboard.dart';

void main() {
  final png = [0x89, 0x50, 0x4e, 0x47, 1, 2, 3];
  final src = 'data:image/png;base64,${base64Encode(png)}';

  test('extracts the flattened PNG from a picture group copy', () {
    final html = '<p><img src="$src" alt="Copied picture group" width="240" '
        'height="160" data-journal-flow="front" data-journal-group-copy="1"></p>';
    expect(journalGroupCopyPng(html), png);
  });

  test('ignores ordinary copies that contain images', () {
    expect(journalGroupCopyPng('<p><img src="$src"></p>'), isNull);
    expect(journalGroupCopyPng('<p>Text only</p>'), isNull);
  });

  test('returns null for a group copy with an unreadable image', () {
    expect(
      journalGroupCopyPng('<img src="data:image/png;base64,%%%" data-journal-group-copy="1">'),
      isNull,
    );
  });
}
