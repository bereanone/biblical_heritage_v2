import 'dart:convert';

import 'package:flutter/services.dart';

const journalExploraFamily = 'Explora';
const journalExploraAsset = 'assets/journal/Explora-Regular.ttf';
const journalAlmendraDisplayFamily = 'Almendra Display';
const journalAlmendraDisplayAsset =
    'assets/journal/AlmendraDisplay-Regular.ttf';

final _exploraReference = RegExp(
  r'''(?:font-family\s*:\s*['"]?|data-journal-drop-cap-font\s*=\s*['"])Explora\b''',
  caseSensitive: false,
);

bool journalUsesExplora(String html) => _exploraReference.hasMatch(html);

final _almendraReference = RegExp(
  r'''(?:font-family\s*:\s*['\"]?Almendra Display\b|data-journal-drop-cap-font\s*=\s*['\"]Almendra Display\b)''',
  caseSensitive: false,
);

bool journalUsesAlmendraDisplay(String html) =>
    _almendraReference.hasMatch(html);

bool journalUsesDecorativeFont(String html) =>
    journalUsesExplora(html) || journalUsesAlmendraDisplay(html);

Future<Uint8List> loadJournalExplora() async {
  final asset = await rootBundle.load(journalExploraAsset);
  return asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes);
}

Future<Uint8List> loadJournalAlmendraDisplay() async {
  final asset = await rootBundle.load(journalAlmendraDisplayAsset);
  return asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes);
}

String journalAlmendraDisplayCss(Uint8List bytes) =>
    '@font-face{font-family:"Almendra Display";src:url(data:font/ttf;base64,${base64Encode(bytes)}) format("truetype");font-display:swap}';

Future<String> journalEditorDecorativeFontCss() async =>
    '${journalExploraCss(await loadJournalExplora())}${journalAlmendraDisplayCss(await loadJournalAlmendraDisplay())}';

String journalExploraCss(Uint8List bytes) =>
    "@font-face{font-family:Explora;src:url(data:font/ttf;base64,${base64Encode(bytes)}) format('truetype');font-display:swap}";

Future<String> journalHtmlWithDecorativeFonts(String html) async {
  final css = StringBuffer();
  if (journalUsesExplora(html)) {
    css.write(journalExploraCss(await loadJournalExplora()));
  }
  if (journalUsesAlmendraDisplay(html)) {
    css.write(journalAlmendraDisplayCss(await loadJournalAlmendraDisplay()));
  }
  return css.isEmpty
      ? html
      : html.replaceFirst('</head>', '<style>$css</style></head>');
}
