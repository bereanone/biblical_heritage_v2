import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _asset = 'assets/journal/webster_1828.json.gz';

final _endPunctuation = RegExp(
  r"""^[\s.,!?;:"'“”()\[\]{}…]+|[\s.,!?;:"'“”()\[\]{}…]+$""",
);
final _headword = RegExp(
  r"^[a-z]+(?:['-][a-z]+)*(?: [a-z]+(?:['-][a-z]+)*){0,2}$",
);
final _dash = RegExp('[‐‑–]');
final _apostrophe = RegExp('[‘’]');

String? websterLookupTerm(String selection) {
  final word = selection
      .toLowerCase()
      .replaceAll(_apostrophe, "'")
      .replaceAll(_dash, '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(_endPunctuation, '');
  return word.length <= 64 && _headword.hasMatch(word) ? word : null;
}

typedef WebsterDefinition = ({String headword, String text});

class WebsterDictionary {
  WebsterDictionary();
  static final instance = WebsterDictionary();

  Future<Map<String, String>>? _entries;

  Future<WebsterDefinition?> lookup(String selection) async {
    final word = websterLookupTerm(selection);
    if (word == null) return null;
    final entries = await (_entries ??= _load());
    for (final headword in _lookupForms(word)) {
      final text = entries[headword];
      if (text != null) return (headword: headword, text: text);
    }
    return null;
  }

  Future<List<String>> searchHeadwords(String query, {int limit = 24}) async {
    final prefix = websterLookupTerm(query);
    if (prefix == null || limit <= 0) return const [];
    final entries = await (_entries ??= _load());
    final matches = <String>{
      ..._lookupForms(prefix).where(entries.containsKey),
      ...entries.keys.where((word) => word.startsWith(prefix)).take(limit),
    };
    return matches.take(limit).toList(growable: false);
  }

  Future<Map<String, String>> _load() async {
    try {
      final data = await rootBundle.load(_asset);
      return await compute(
        _decodeDictionary,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } catch (_) {
      _entries = null;
      rethrow;
    }
  }
}

Iterable<String> _lookupForms(String word) sync* {
  yield word;
  if (word.endsWith("'s")) {
    yield word.substring(0, word.length - 2);
  } else if (word.endsWith('ies') && word.length > 4) {
    yield '${word.substring(0, word.length - 3)}y';
  } else if (word.endsWith('s') && word.length > 3 && !word.endsWith('ss')) {
    yield word.substring(0, word.length - 1);
    if (word.endsWith('es')) yield word.substring(0, word.length - 2);
  } else if (word.endsWith('eth') && word.length > 5) {
    final stem = word.substring(0, word.length - 3);
    yield stem;
    yield '${stem}e';
  }
}

Map<String, String> _decodeDictionary(Uint8List bytes) =>
    (jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>)
        .cast<String, String>();
