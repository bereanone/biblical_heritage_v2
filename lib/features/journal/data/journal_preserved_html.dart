import 'package:html/parser.dart' as parser;

/// Complete, standard HTML documents keep their own CSS and DOM. Journal
/// fragments continue to use the paged editor and its existing normalization.
bool journalIsCompleteHtml(String source) => RegExp(
  r'^\s*(?:<!doctype\s+html[^>]*>\s*)?<html\b',
  caseSensitive: false,
).hasMatch(source);

/// Remove active content without rewriting a safe document's original bytes.
/// Rendering additionally runs in a script-disabled, offline sandbox.
String journalPreserveHtml(String source) {
  final document = parser.parse(source);
  var changed = false;
  for (final element
      in document
          .querySelectorAll(
            'script,iframe,object,embed,base,form,input,textarea,button',
          )
          .toList()) {
    element.remove();
    changed = true;
  }
  for (final element in document.querySelectorAll('*')) {
    if ((element.localName == 'meta' &&
            element.attributes['http-equiv']?.toLowerCase() == 'refresh') ||
        (element.localName == 'link' &&
            element.attributes['rel']?.toLowerCase() == 'import')) {
      element.remove();
      changed = true;
      continue;
    }
    for (final key in element.attributes.keys.toList()) {
      final name = key.toString().toLowerCase();
      final value = element.attributes[key]!;
      final compact = value
          .replaceAll(RegExp(r'[\x00-\x20]'), '')
          .toLowerCase();
      if (name.startsWith('on') ||
          name == 'srcdoc' ||
          ((name == 'href' ||
                  name == 'src' ||
                  name == 'xlink:href' ||
                  name == 'action' ||
                  name == 'formaction') &&
              (compact.startsWith('javascript:') ||
                  compact.startsWith('vbscript:') ||
                  compact.startsWith('data:text/html')))) {
        element.attributes.remove(key);
        changed = true;
      }
    }
  }
  return !changed && journalIsCompleteHtml(source)
      ? source
      : '<!doctype html>\n${document.documentElement!.outerHtml}';
}
