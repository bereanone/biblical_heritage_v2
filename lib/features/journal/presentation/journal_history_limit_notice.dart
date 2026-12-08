import 'package:flutter/material.dart';

import '../data/journal_repository.dart';

/// Share of the version limit at which Version History mentions it (90%).
const journalHistoryNoticeShare = 0.9;

/// A calm note for Version History once a document's retained versions are
/// close to the history limit, or null below it. [retained] counts the stored
/// history records before repeated copies are hidden from the list.
String? journalHistoryLimitNotice(
  int retained, {
  int limit = JournalRepository.maxHistoryVersions,
}) {
  if (retained < (limit * journalHistoryNoticeShare).ceil()) return null;
  final days = JournalRepository.historyRetention.inDays;
  return retained >= limit
      ? 'This document keeps up to $limit versions and has reached that '
            'limit, so the oldest are removed as new ones are kept. Versions '
            'older than $days days are also removed.'
      : 'This document has $retained of its $limit versions. After $limit, '
            'the oldest are removed as new ones are kept. Versions older than '
            '$days days are also removed.';
}

/// Shown once, at the top of the version list; read as one sentence by
/// screen readers.
class JournalHistoryLimitNotice extends StatelessWidget {
  const JournalHistoryLimitNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }
}
