import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

const journalCellPaddingAttribute = 'data-journal-cell-padding';
const _paddedCells =
    ':is(table[$journalCellPaddingAttribute] > :is(tbody,thead,tfoot) > tr > :is(td,th),'
    ':is(td,th)[$journalCellPaddingAttribute])';
const journalTableAppearanceCss =
    """
:is(td,th) > :is(p,h1,h2,h3,h4,h5,h6,pre){overflow-wrap:anywhere;white-space:pre-wrap;overflow-x:clip}
table[data-journal-table-background="solid"]{background-color:#fff}
table[data-journal-table-background="transparent"]{background-color:transparent}
table[data-journal-text-box] > tbody > tr > td{border:0}
$_paddedCells{padding:var(--journal-cell-padding)}
$_paddedCells>:first-child{margin-top:0}
$_paddedCells>:last-child:not([style*="margin-bottom"]){margin-bottom:0}
""";

List<double>? readJournalCellPadding(String? value) {
  if (value == null ||
      !RegExp(
        r'^(?:\d{1,2}(?:\.\d{1,2})? ){3}\d{1,2}(?:\.\d{1,2})?$',
      ).hasMatch(value)) {
    return null;
  }
  final sides = value.split(' ').map(double.parse).toList();
  return sides.every((points) => points <= 72) ? sides : null;
}

String journalCellPaddingLengths(List<double> sides) =>
    sides.map((points) => '${points}pt').join(' ');

/// The first row covers the complete column grid, including merged cells.
List<int>? journalTableColumnWidths(dom.Element table) {
  final row = table.querySelector('tr');
  if (row == null) return null;
  final result = <int>[];
  for (final cell in row.children.where(
    (element) => const {'td', 'th'}.contains(element.localName),
  )) {
    final raw = cell.attributes['colwidth'];
    if (raw == null || !RegExp(r'^\d+(,\d+)*$').hasMatch(raw)) return null;
    final widths = raw.split(',').map(int.parse).toList();
    final span = int.tryParse(cell.attributes['colspan'] ?? '') ?? 1;
    if (widths.length != span || widths.any((width) => width <= 0)) return null;
    result.addAll(widths);
  }
  return result.isEmpty ? null : result;
}

/// Portable browser/PDF layout uses the saved column proportions. Journal
/// keeps colwidth on cells; HTML colgroups are rebuilt rather than trusted.
String journalTableLayoutHtml(String source) {
  if (!source.contains('colwidth=')) return source;
  final fragment = html.parseFragment(source);
  for (final table in fragment.querySelectorAll('table')) {
    final widths = journalTableColumnWidths(table);
    if (widths == null) continue;
    for (final old
        in table.children
            .where((node) => node.localName == 'colgroup')
            .toList()) {
      old.remove();
    }
    final total = widths.fold<int>(0, (sum, width) => sum + width);
    final group = dom.Element.tag('colgroup');
    for (final width in widths) {
      group.append(
        dom.Element.tag('col')
          ..attributes['style'] =
              'width: ${(width * 100 / total).toStringAsFixed(4)}%',
      );
    }
    table.nodes.insert(0, group);
  }
  return fragment.outerHtml;
}
