import 'package:html/dom.dart' as dom;

final _paragraphTag = RegExp(r'^(?:p|h[1-6])$');
final _controlCharacter = RegExp(r'[\x00-\x1f\x7f]');
final _tabStops = RegExp(r'^[1-9][0-9]{0,3}(?: [1-9][0-9]{0,3}){0,63}$');

/// Retains validated paragraph metadata when a portable note is reopened.
void restoreJournalParagraphMetadata(
  dom.Element element,
  Map<Object, String> old,
) {
  if (!_paragraphTag.hasMatch(element.localName ?? '')) return;
  final name = old['data-journal-style'];
  if (name != null &&
      name.isNotEmpty &&
      name.trim() == name &&
      name.runes.length <= 40 &&
      !_controlCharacter.hasMatch(name)) {
    element.attributes['data-journal-style'] = name;
  }
  final stops = old['data-journal-stops'];
  if (stops != null && _tabStops.hasMatch(stops)) {
    element.attributes['data-journal-stops'] = stops;
  }
}
