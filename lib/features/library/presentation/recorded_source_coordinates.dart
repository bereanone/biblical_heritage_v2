/// Preserve word identity across EPUB whitespace, poetry and printed page marks.
/// Dart indices are UTF-16, as are saved source word coordinates.
class RecordedSourceCoordinates {
  RecordedSourceCoordinates(this.cueText, this.readerText) {
    cueWords = _tokens(cueText);
    final allReaderWords = _tokens(readerText);
    final wanted = cueWords.map((m) => _word(m.group(0)!)).toList();
    final actual = allReaderWords.map((m) => _word(m.group(0)!)).toList();
    var match = -1;
    for (
      var i = 0;
      wanted.isNotEmpty && i + wanted.length <= actual.length;
      i++
    ) {
      if (actual[i] != wanted.first) continue;
      var same = true;
      for (var j = 1; j < wanted.length; j++) {
        if (actual[i + j] != wanted[j]) {
          same = false;
          break;
        }
      }
      if (!same) continue;
      // Repeated complete passages are ambiguous; never guess which one.
      if (match >= 0) {
        match = -1;
        break;
      }
      match = i;
    }
    compatible = match >= 0;
    readerWords = compatible
        ? allReaderWords.sublist(match, match + wanted.length)
        : const [];
    _partialReader = compatible && wanted.length != actual.length;
  }
  late final bool _partialReader;
  final String cueText;
  final String readerText;
  late final List<RegExpMatch> cueWords;
  late final List<RegExpMatch> readerWords;
  late final bool compatible;
  static List<RegExpMatch> _tokens(String text) => RegExp(
    r"\[\d+\]|[A-Za-z0-9]+(?:['’][A-Za-z]+)?",
  ).allMatches(text).where((m) => !m.group(0)!.startsWith('[')).toList();
  static String _word(String text) => text.toLowerCase().replaceAll('’', "'");
  int? readerToCue(int offset) {
    if (_partialReader &&
        (offset < readerWords.first.start || offset > readerWords.last.end)) {
      return null;
    }
    return _translate(offset, readerText, cueText, readerWords, cueWords);
  }

  int? cueToReader(int offset) {
    if (_partialReader) {
      if (offset <= 0) return readerWords.first.start;
      if (offset >= cueText.length) return readerWords.last.end;
    }
    return _translate(offset, cueText, readerText, cueWords, readerWords);
  }

  int? _translate(
    int offset,
    String source,
    String destination,
    List<RegExpMatch> from,
    List<RegExpMatch> to,
  ) {
    if (!compatible) return null;
    if (source == destination) return offset.clamp(0, source.length);
    if (offset <= 0) return 0;
    if (offset >= source.length) return destination.length;
    var low = 0;
    var high = from.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (from[mid].end < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low < from.length) {
      if (from[low].start > offset) return low == 0 ? 0 : to[low - 1].end;
      return to[low].start +
          (offset - from[low].start).clamp(0, to[low].end - to[low].start);
    }
    return destination.length;
  }
}
