import 'package:flutter/material.dart';

/// Word-by-word changes between two versions of a page's text, shown like
/// Google Docs' "Show changes": added words highlighted, removed words
/// struck through.

enum JournalChange { same, added, removed }

class JournalChangePart {
  const JournalChangePart(this.text, this.change);

  final String text;
  final JournalChange change;
}

/// The longest common run of [a] and [b], as pairs of matching indexes.
List<(int, int)> _common(List<String> a, List<String> b) {
  final rows = a.length + 1, cols = b.length + 1;
  final table = List.generate(rows, (_) => List<int>.filled(cols, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      table[i][j] = a[i] == b[j]
          ? table[i + 1][j + 1] + 1
          : (table[i + 1][j] >= table[i][j + 1]
                ? table[i + 1][j]
                : table[i][j + 1]);
    }
  }
  final pairs = <(int, int)>[];
  var i = 0, j = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      pairs.add((i++, j++));
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return pairs;
}

/// Too large to compare word by word: the whole run is shown as replaced.
const _largest = 250000;

List<JournalChangePart> _diff(
  List<String> older,
  List<String> newer,
  List<JournalChangePart> Function(String, String) inner,
  String join,
) {
  final out = <JournalChangePart>[];
  if (older.length * newer.length > _largest) {
    if (older.isNotEmpty) {
      out.add(JournalChangePart(older.join(join), JournalChange.removed));
    }
    if (newer.isNotEmpty) {
      out.add(JournalChangePart(newer.join(join), JournalChange.added));
    }
    return out;
  }
  var i = 0, j = 0;
  void gap(int toI, int toJ) {
    final gone = older.sublist(i, toI), come = newer.sublist(j, toJ);
    final paired = gone.length < come.length ? gone.length : come.length;
    for (var k = 0; k < paired; k++) {
      out.addAll(inner(gone[k], come[k]));
    }
    for (final text in gone.skip(paired)) {
      out.add(JournalChangePart(text, JournalChange.removed));
    }
    for (final text in come.skip(paired)) {
      out.add(JournalChangePart(text, JournalChange.added));
    }
  }

  for (final (oi, ni) in _common(older, newer)) {
    gap(oi, ni);
    out.add(JournalChangePart(newer[ni], JournalChange.same));
    i = oi + 1;
    j = ni + 1;
  }
  gap(older.length, newer.length);
  return out;
}

List<String> _words(String line) =>
    RegExp(r'\s+|[^\s]+').allMatches(line).map((m) => m.group(0)!).toList();

/// The changes, one list of parts per line of the newer text, removed lines
/// included where they were.
List<List<JournalChangePart>> journalTextChanges(String older, String newer) {
  final lines = _diff(
    older.split('\n'),
    newer.split('\n'),
    (a, b) => [JournalChangePart('\u0000$a\u0001$b', JournalChange.same)],
    '\n',
  );
  final out = <List<JournalChangePart>>[];
  for (final line in lines) {
    if (line.text.startsWith('\u0000')) {
      final split = line.text.indexOf('\u0001');
      final a = line.text.substring(1, split),
          b = line.text.substring(split + 1);
      out.add(
        _diff(
          _words(a),
          _words(b),
          (x, y) => [
            JournalChangePart(x, JournalChange.removed),
            JournalChangePart(y, JournalChange.added),
          ],
          '',
        ),
      );
    } else {
      out.add([line]);
    }
  }
  return out;
}

/// The changed page as text, with added words highlighted and removed
/// words struck through.
List<Widget> journalChangeLines(
  BuildContext context,
  String older,
  String newer,
) {
  final theme = Theme.of(context);
  final base = theme.textTheme.bodyLarge!.copyWith(
    color: theme.colorScheme.onSurface,
    height: 1.45,
  );
  final added = base.copyWith(
    backgroundColor: Colors.green.withValues(alpha: 0.28),
  );
  final removed = base.copyWith(
    color: theme.colorScheme.error,
    decoration: TextDecoration.lineThrough,
    decorationColor: theme.colorScheme.error,
  );
  return [
    for (final line in journalTextChanges(older, newer))
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(
            children: [
              for (final part in line)
                TextSpan(
                  text: part.text,
                  style: switch (part.change) {
                    JournalChange.same => base,
                    JournalChange.added => added,
                    JournalChange.removed => removed,
                  },
                ),
            ],
          ),
        ),
      ),
  ];
}
