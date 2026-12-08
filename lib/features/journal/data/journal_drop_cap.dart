import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

const journalDropCapText = 'data-journal-drop-cap-text';

dom.Element? journalLeadingDropCap(dom.Element paragraph) {
  final first = paragraph.nodes
      .skipWhile(
        (node) =>
            (node is dom.Text && node.data.trim().isEmpty) ||
            (node is dom.Element && node.localName == 'br'),
      )
      .firstOrNull;
  return first is dom.Element &&
          first.localName == 'span' &&
          const {
            'start',
            'inline',
          }.contains(first.attributes[journalDropCapText]) &&
          first.text.trim().isNotEmpty
      ? first
      : null;
}

String normalizeJournalDropCaps(String source) {
  if (!source.contains(journalDropCapText)) return source;
  final fragment = html.parseFragment(source);
  var changed = false;
  for (final paragraph in fragment.querySelectorAll('p')) {
    final cap = journalLeadingDropCap(paragraph);
    if (cap != null && cap.attributes[journalDropCapText] == 'inline') {
      cap.attributes[journalDropCapText] = 'start';
      changed = true;
    }
  }
  return changed ? fragment.outerHtml : source;
}
