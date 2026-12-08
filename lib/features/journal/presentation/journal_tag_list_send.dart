import 'package:flutter/material.dart';

import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../data/journal_tag_list.dart';
import '../data/journal_tag_list_sender.dart';
import 'journal_tag_list_dialog.dart';

/// What the Journal's #Tags button offers while a document is open.
enum JournalTagAction { open, sendList, sendEntry, startEntry }

/// Asks what to do with #tags for the open document. [returning] names the
/// list the page came from, when it did.
Future<JournalTagAction?> chooseJournalTagAction(
  BuildContext context, {
  required bool hasSelection,
  String? returning,
}) => showDialog<JournalTagAction>(
  context: context,
  builder: (context) {
    Widget option(
      JournalTagAction action,
      IconData icon,
      String title,
      String detail,
    ) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(detail),
      onTap: () => Navigator.pop(context, action),
    );
    final what = hasSelection ? 'the selection' : 'this page';
    return SimpleDialog(
      title: const Text('#Tags'),
      children: [
        option(
          JournalTagAction.open,
          Icons.tag,
          'Open a #tag list…',
          'Read or insert its entries, or see linked notes',
        ),
        option(
          JournalTagAction.sendList,
          Icons.playlist_add,
          returning == null
              ? 'Send $what as a #tag list…'
              : 'Send $what back to $returning…',
          'Each entry becomes an entry in the list',
        ),
        option(
          JournalTagAction.sendEntry,
          Icons.note_add_outlined,
          'Send $what as one entry…',
          'Added to a list you choose, named after the document',
        ),
        option(
          JournalTagAction.startEntry,
          Icons.horizontal_rule,
          'Start New Entry here',
          'Or join this line to the entry above, if it starts one',
        ),
      ],
    );
  },
);

/// Sends [html] to a #tag list, asking for the list and how to send it.
Future<void> sendJournalTagList(
  BuildContext context, {
  required String html,
  required String documentTitle,
}) async {
  final draft = journalReadTagList(html);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (draft.entries.isEmpty) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('There are no entries on this page.')),
    );
    return;
  }
  final repository = HashTagRepository();
  final choice = await _choose(context, repository, draft, documentTitle);
  if (choice == null || !context.mounted) return;
  try {
    final sent = await journalSendTagList(
      repository: repository,
      draft: draft,
      name: choice.name,
      mode: choice.mode,
      category: choice.category,
    );
    messenger?.showSnackBar(SnackBar(content: Text(_sentMessage(sent))));
  } on JournalTagListProblems catch (problems) {
    if (context.mounted) await _showProblems(context, problems);
  } on FormatException catch (error) {
    messenger?.showSnackBar(SnackBar(content: Text(error.message)));
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('The list could not be sent. Nothing was changed.'),
      ),
    );
  }
}

/// Asks which list to send to, and how. A page that came from a list
/// offers to update that list.
Future<JournalTagListChoice?> _choose(
  BuildContext context,
  HashTagRepository repository,
  JournalTagListDraft draft,
  String documentTitle,
) async {
  final summaries = await repository.loadSummaries();
  final key = repository.normalizeTagName(draft.name ?? '').toLowerCase();
  final returning = !draft.returning || key.isEmpty
      ? null
      : summaries.where((tag) => tag.tag.toLowerCase() == key).firstOrNull;
  final existing = returning == null
      ? const <HashTagEntry>[]
      : await repository.loadEntries(
          returning.tag,
          category: returning.category,
        );
  if (!context.mounted) return null;
  return showDialog<JournalTagListChoice>(
    context: context,
    builder: (_) => JournalSendListDialog(
      draft: draft,
      summaries: summaries,
      returning: returning,
      plan: returning == null
          ? null
          : journalTagListPlan(draft, existing, JournalTagListMode.update),
      suggestedName: draft.name ?? _suggestedName(documentTitle),
      repository: repository,
    ),
  );
}

String _sentMessage(JournalTagListSent sent) {
  final parts = [
    if (sent.kept > 0) '${sent.kept} kept',
    if (sent.added > 0) '${sent.added} added',
    if (sent.removed > 0) '${sent.removed} moved to the Trash',
    if (sent.pictures > 0)
      '${sent.pictures} picture${sent.pictures == 1 ? '' : 's'}',
  ];
  return 'Sent to ${sent.tag}: ${parts.join(', ')}.';
}

Future<void> _showProblems(
  BuildContext context,
  JournalTagListProblems problems,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Some entries are too large'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(child: Text(problems.problems.join('\n\n'))),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('OK'),
      ),
    ],
  ),
);

String _suggestedName(String title) {
  final words = title
      .replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '')
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .take(4)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join();
  return words.isEmpty ? '' : '#$words';
}
