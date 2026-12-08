/// Translate a source UTF-16 position into its displayed text buffer.
/// Historical EPUB source line breaks collapse to spaces in formatted runs;
/// first-line indents and appended reference labels are presentation only.
/// Match every non-whitespace character exactly before accepting a mapping.
int? canonicalRenderedSpeechOffset({
  required String sourceText,
  required String renderedText,
  required int sourceOffset,
}) {
  if (sourceText.trim().isEmpty) return null;
  final whitespace = RegExp(r'\s|\u00a0');
  bool isSpace(String text, int i) => whitespace.hasMatch(text[i]);
  final wanted = sourceOffset.clamp(0, sourceText.length);
  var display = 0;
  int? result;
  for (var source = 0; source < sourceText.length; source++) {
    if (isSpace(sourceText, source)) continue;
    while (display < renderedText.length && isSpace(renderedText, display)) {
      display++;
    }
    if (display >= renderedText.length ||
        sourceText[source] != renderedText[display]) {
      return null;
    }
    if (result == null && source >= wanted) result = display;
    display++;
  }
  return result ?? display;
}
