/// Absolute CSS lengths converted to Word twentieths of a point.
int? journalCssTwips(String? value) {
  final match = RegExp(
    r'^(-?(?:\d+(?:\.\d+)?|\.\d+))(px|pt|in|cm|mm|pc)$',
    caseSensitive: false,
  ).firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  final length = double.tryParse(match.group(1)!);
  if (length == null || !length.isFinite) return null;
  final factor = switch (match.group(2)!.toLowerCase()) {
    'px' => 15.0,
    'in' => 1440.0,
    'cm' => 1440 / 2.54,
    'mm' => 1440 / 25.4,
    'pc' => 240.0,
    _ => 20.0,
  };
  final twips = length * factor;
  return twips.isFinite ? twips.round() : null;
}

/// Paragraph spacing carried by both the Word and PDF document builders.
class JournalWordSpacing {
  const JournalWordSpacing({this.before, this.after, this.lines});

  final int? before, after, lines;

  JournalWordSpacing forProperties(Map<String, String> properties) =>
      JournalWordSpacing(
        before: _paragraphLength(properties['margin-top']) ?? before,
        after: _paragraphLength(properties['margin-bottom']) ?? after,
        lines: _lineSpacing(properties['line-height']) ?? lines,
      );
}

int? _paragraphLength(String? value) {
  if (value?.trim() == '0') return 0;
  final length = journalCssTwips(value);
  return length == null || length < 0 ? null : length;
}

int? _lineSpacing(String? value) {
  final lines = double.tryParse(value ?? '');
  if (lines == null || !lines.isFinite || lines < .5 || lines > 5) return null;
  return (lines * 240).round();
}
