import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'journal_history_limit_notice.dart';
import 'journal_version_diff.dart';
import 'journal_version_preview.dart';

/// Version History, laid out like Google Docs and Word: the chosen version
/// shown as a page, and on the side a list of versions grouped by day, with
/// the current version at the top. Repeated copies are left out, and "Show
/// changes" highlights what each version changed.

/// One version of a Journal document. The current version has no [row].
class JournalVersion {
  JournalVersion(Map<String, Object?> this.row)
    : saved = DateTime.fromMillisecondsSinceEpoch(row['saved'] as int),
      title = (row['title'] as String?) ?? '',
      html = (row['html'] as String?) ?? '';

  JournalVersion.current({required this.title, required this.html})
    : row = null,
      saved = DateTime.now();

  final Map<String, Object?>? row;
  final DateTime saved;
  final String title, html;
  late final String text = journalPlainText(html);
  late final String _look = journalVisiblePage(html);

  bool get isCurrent => row == null;

  /// True when the two would look the same on the page.
  bool sameAs(JournalVersion other) =>
      title == other.title && (html == other.html || _look == other._look);

  /// Why the version was kept, when it was for a reason worth showing.
  String? get reason => switch (row?['reason']) {
    'Before recovery' => 'Before an earlier version was restored',
    'Opened original' => 'When the file was opened',
    'Saved to original' => 'When saved to the file',
    _ => null,
  };
}

/// The versions worth listing: the current one first, then each saved
/// version that differs from the one after it. Copies are left out.
List<JournalVersion> journalDistinctVersions(
  JournalVersion current,
  List<Map<String, Object?>> rows,
) {
  final out = [current];
  for (final row in rows) {
    final version = JournalVersion(row);
    if (!version.sameAs(out.last)) out.add(version);
  }
  return out;
}

/// What a version changed from the one before it, like "12 words added,
/// 3 removed" or "Formatting changed".
String journalVersionSummary(JournalVersion version, JournalVersion? older) {
  if (older == null) return 'Oldest saved version';
  if (version.text == older.text) {
    return version.title != older.title
        ? 'Title changed'
        : 'Formatting changed';
  }
  var added = 0, removed = 0;
  for (final line in journalTextChanges(older.text, version.text)) {
    for (final part in line) {
      final words = journalWordCount(part.text);
      if (part.change == JournalChange.added) added += words;
      if (part.change == JournalChange.removed) removed += words;
    }
  }
  String count(int n) => n == 1 ? '1 word' : '$n words';
  if (added > 0 && removed > 0)
    return '${count(added)} added, $removed removed';
  if (added > 0) return '${count(added)} added';
  if (removed > 0) return '${count(removed)} removed';
  return 'Text edited';
}

const _blocks = {
  'p',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'li',
  'tr',
  'blockquote',
  'pre',
  'table',
  'ul',
  'ol',
  'figure',
  'hr',
};

/// The text of a page, with paragraphs on their own lines and table cells
/// kept apart, so it reads as written instead of running together.
String journalPlainText(String html) {
  final out = StringBuffer();
  void walk(dom.Node node) {
    if (node is dom.Text) {
      out.write(node.text.replaceAll(RegExp(r'\s+'), ' '));
      return;
    }
    if (node is! dom.Element && node is! dom.DocumentFragment) return;
    final tag = node is dom.Element ? node.localName : null;
    if (tag == 'br') {
      out.write('\n');
      return;
    }
    if (tag == 'style' || tag == 'script') return;
    for (final child in node.nodes) {
      walk(child);
    }
    if (tag == 'td' || tag == 'th') out.write('   ');
    if (_blocks.contains(tag)) out.write('\n');
  }

  walk(html_parser.parseFragment(html));
  return out
      .toString()
      .split('\n')
      .map((line) => line.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();
}

int journalWordCount(String text) =>
    RegExp(r"[\p{L}\p{N}']+", unicode: true).allMatches(text).length;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _time(DateTime value) {
  final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${value.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today", "Yesterday", "Friday, December 5", or with the year.
String journalVersionDay(DateTime saved, DateTime now) {
  final ago = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(saved.year, saved.month, saved.day)).inDays;
  if (ago == 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  final date = '${_fullMonths[saved.month - 1]} ${saved.day}';
  if (saved.year == now.year) {
    return '${_fullWeekdays[saved.weekday - 1]}, $date';
  }
  return '$date, ${saved.year}';
}

const _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _fullWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String journalVersionTime(DateTime saved) => _time(saved);

/// "Today, 8:09 AM", "Yesterday, 4:45 PM", "Fri, Dec 5, 4:45 PM", or with
/// the year for an older version.
String journalVersionDate(DateTime saved, DateTime now) {
  final day = DateTime(saved.year, saved.month, saved.day);
  final today = DateTime(now.year, now.month, now.day);
  final time = _time(saved);
  final ago = today.difference(day).inDays;
  if (ago == 0) return 'Today, $time';
  if (ago == 1) return 'Yesterday, $time';
  final date = '${_months[saved.month - 1]} ${saved.day}';
  if (saved.year == now.year) {
    return '${_weekdays[saved.weekday - 1]}, $date, $time';
  }
  return '$date, ${saved.year}, $time';
}

/// Shows Version History and returns the saved version to restore, or null.
Future<Map<String, Object?>?> showJournalVersionHistory(
  BuildContext context, {
  required List<Map<String, Object?>> versions,
  required String currentTitle,
  required String currentHtml,
}) {
  final phone = MediaQuery.sizeOf(context).width < 600;
  final child = _VersionHistory(
    // Counted before copies are hidden: this is what the limit applies to.
    notice: journalHistoryLimitNotice(versions.length),
    versions: journalDistinctVersions(
      JournalVersion.current(title: currentTitle, html: currentHtml),
      versions,
    ),
  );
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (_) =>
        phone ? Dialog.fullscreen(child: child) : Dialog(child: child),
  );
}

class _VersionHistory extends StatefulWidget {
  const _VersionHistory({required this.versions, this.notice});
  final String? notice;

  /// The current version first, then older ones, newest first.
  final List<JournalVersion> versions;

  @override
  State<_VersionHistory> createState() => _VersionHistoryState();
}

class _VersionHistoryState extends State<_VersionHistory> {
  /// Which version is shown. On a phone, null means the list is showing.
  int? _chosen;
  bool _showChanges = false;
  bool _started = false;
  final _summaries = <int, String>{};

  List<JournalVersion> get _versions => widget.versions;

  JournalVersion? _older(int index) =>
      index + 1 < _versions.length ? _versions[index + 1] : null;

  String _summary(int index) => _summaries[index] ??= journalVersionSummary(
    _versions[index],
    _older(index),
  );

  String _heading(JournalVersion version) => version.isCurrent
      ? 'Current version'
      : '${journalVersionDay(version.saved, DateTime.now())}, '
            '${journalVersionTime(version.saved)}';

  Widget _list(bool wide) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final items = <Widget>[
      if (widget.notice case final notice?) JournalHistoryLimitNotice(notice),
    ];
    String? day;
    for (var i = 0; i < _versions.length; i++) {
      final version = _versions[i];
      if (!version.isCurrent) {
        final label = journalVersionDay(version.saved, now);
        if (label != day) {
          day = label;
          items.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(label, style: theme.textTheme.labelLarge),
            ),
          );
        }
      }
      final reason = version.reason;
      items.add(
        ListTile(
          dense: true,
          selected: wide && _chosen == i,
          title: Text(
            version.isCurrent
                ? 'Current version'
                : journalVersionTime(version.saved),
          ),
          subtitle: Text([_summary(i), ?reason].join('\n')),
          trailing: wide ? null : const Icon(Icons.chevron_right),
          onTap: () => setState(() => _chosen = i),
        ),
      );
    }
    if (_versions.length == 1) {
      items.add(
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No earlier versions yet. Journal keeps a version as you make '
            'changes, for up to 90 days.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    return ListView(children: items);
  }

  Widget _preview(int index) {
    final version = _versions[index];
    final older = _older(index);
    final wordsChanged = older != null && older.text != version.text;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(_heading(version), style: theme.textTheme.titleMedium),
              Tooltip(
                message: older == null
                    ? 'This is the oldest saved version, so there is '
                          'nothing earlier to compare it with'
                    : 'Highlight what this version added and removed',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Show changes'),
                    Switch(
                      value: _showChanges && older != null,
                      onChanged: older == null
                          ? null
                          : (value) => setState(() => _showChanges = value),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _showChanges && wordsChanged
              ? JournalVersionSheet(
                  key: ValueKey('changes-$index'),
                  children: journalChangeLines(
                    context,
                    older.text,
                    version.text,
                  ),
                )
              : JournalVersionPage(
                  key: ValueKey('page-$index'),
                  notice: _showChanges && older != null
                      ? (older.title != version.title
                            ? 'No words on the page changed. The title was '
                                  '"${older.title}".'
                            : 'No words changed in this version, only '
                                  'formatting such as bold, headings, '
                                  'colours or tables.')
                      : null,
                  title: version.title,
                  html: version.html,
                ),
        ),
      ],
    );
  }

  /// The title, with a way back to the list while one version shows.
  Widget _header({required bool previewing}) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
    child: Row(
      children: [
        if (previewing)
          IconButton(
            tooltip: 'All versions',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => setState(() => _chosen = null),
          )
        else
          const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Version History',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
      ],
    ),
  );

  /// Close, and Restore This Version when a version shows.
  Widget _buttons(int? chosen, {required bool showRestore}) {
    final restorable = chosen != null && !_versions[chosen].isCurrent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (showRestore)
            Tooltip(
              message: restorable
                  ? 'Replace the document with this version. What you '
                        'have now is kept as a version.'
                  : 'This is the version you have now',
              child: FilledButton(
                onPressed: restorable
                    ? () => Navigator.pop(context, _versions[chosen].row)
                    : null,
                child: const Text('Restore This Version'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 700;
    if (!_started) {
      _started = true;
      // Open on the newest earlier version, as Google Docs does.
      if (wide) _chosen = _versions.length > 1 ? 1 : 0;
    }
    final chosen = _chosen;
    final previewing = !wide && chosen != null;
    final body = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _preview(chosen ?? 0)),
              const VerticalDivider(width: 1),
              SizedBox(width: 280, child: _list(true)),
            ],
          )
        : previewing
        ? _preview(chosen)
        : _list(false);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(previewing: previewing),
        const Divider(height: 1),
        Expanded(child: body),
        const Divider(height: 1),
        _buttons(chosen, showRestore: wide || previewing),
      ],
    );
    if (size.width < 600) return SafeArea(child: content);
    return SizedBox(
      width: wide ? (size.width * 0.9).clamp(700.0, 1200.0) : 520,
      height: (size.height * 0.86).clamp(360.0, 900.0),
      child: content,
    );
  }
}
