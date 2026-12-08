import 'package:flutter/material.dart';

import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../data/journal_tag_list.dart';
import '../data/journal_tag_list_sender.dart';

/// What the send dialog chose: how to send, and to which list.
typedef JournalTagListChoice = ({
  JournalTagListMode mode,
  String name,
  String? category,
});

/// Asks which #tag list to send a page to, and how: update the list it
/// came from, start a new list, or add to the end of a list.
class JournalSendListDialog extends StatefulWidget {
  const JournalSendListDialog({
    super.key,
    required this.draft,
    required this.summaries,
    required this.returning,
    required this.plan,
    required this.suggestedName,
    required this.repository,
  });

  final JournalTagListDraft draft;
  final List<HashTagSummary> summaries;
  final HashTagSummary? returning;
  final ({int kept, int added, int removed})? plan;
  final String suggestedName;
  final HashTagRepository repository;

  @override
  State<JournalSendListDialog> createState() => _SendListDialogState();
}

class _SendListDialogState extends State<JournalSendListDialog> {
  late JournalTagListMode _mode = widget.returning == null
      ? JournalTagListMode.newList
      : JournalTagListMode.update;
  late final _name = TextEditingController(
    text: widget.suggestedName.replaceFirst('#', ''),
  );
  late HashTagSummary? _target =
      widget.returning ??
      (widget.summaries.isEmpty ? null : widget.summaries.first);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _typed => widget.repository.normalizeTagName(_name.text);

  String? get _nameProblem {
    if (_mode != JournalTagListMode.newList) return null;
    if (_typed.isEmpty) return 'Name the new list';
    final key = _typed.toLowerCase();
    if (widget.summaries.any((tag) => tag.tag.toLowerCase() == key)) {
      return '$_typed already exists; choose another name or add to it';
    }
    return null;
  }

  void _send() {
    if (_nameProblem != null) return;
    final target = _mode == JournalTagListMode.update
        ? widget.returning
        : _target;
    if (_mode != JournalTagListMode.newList && target == null) return;
    Navigator.pop<JournalTagListChoice>(context, (
      mode: _mode,
      name: _mode == JournalTagListMode.newList ? _typed : target!.tag,
      category: _mode == JournalTagListMode.newList ? null : target!.category,
    ));
  }

  Widget _option(JournalTagListMode mode, String title, String detail) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        selected: _mode == mode,
        leading: Icon(
          _mode == mode ? Icons.radio_button_checked : Icons.radio_button_off,
        ),
        title: Text(title),
        subtitle: Text(detail),
        onTap: () => setState(() => _mode = mode),
      );

  String _updateDetail(({int kept, int added, int removed}) plan) =>
      '${plan.kept} unchanged entr${plan.kept == 1 ? 'y' : 'ies'} kept as '
      'they are, ${plan.added} changed or new'
      '${plan.removed > 0 ? ', ${plan.removed} replaced or removed (moved to '
                'the Trash, where they can be restored)' : ''}.';

  Widget _nameField(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 40, bottom: 8),
    child: TextField(
      controller: _name,
      autofocus: MediaQuery.sizeOf(context).width >= 600,
      decoration: InputDecoration(
        labelText: 'List name',
        prefixText: '#',
        errorText: _nameProblem,
        errorMaxLines: 2,
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _send(),
    ),
  );

  Widget _listPicker() => Padding(
    padding: const EdgeInsets.only(left: 40),
    child: DropdownButton<HashTagSummary>(
      isExpanded: true,
      value: _target,
      items: [
        for (final tag in widget.summaries)
          DropdownMenuItem(
            value: tag,
            child: Text(
              '${tag.displayLabel} (${tag.count})',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (tag) => setState(() => _target = tag),
    ),
  );

  List<Widget> _options(BuildContext context) {
    final entries = widget.draft.entries.length;
    final returning = widget.returning;
    final plan = widget.plan;
    return [
      Text(
        '$entries entr${entries == 1 ? 'y' : 'ies'} on this page. An entry '
        'holds up to ${journalTagEntryMaxCharacters ~/ 1000},000 characters '
        'and $journalTagEntryMaxPictures pictures.',
      ),
      const SizedBox(height: 8),
      if (returning != null && plan != null)
        _option(
          JournalTagListMode.update,
          'Update ${returning.displayLabel}',
          _updateDetail(plan),
        ),
      _option(
        JournalTagListMode.newList,
        'A new list',
        'The list gets its own name.',
      ),
      if (_mode == JournalTagListMode.newList) _nameField(context),
      if (widget.summaries.isNotEmpty)
        _option(
          JournalTagListMode.append,
          'Add to the end of a list',
          'The list keeps its entries; these are added after them.',
        ),
      if (_mode == JournalTagListMode.append) _listPicker(),
    ];
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Send to a #tag list'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: _options(context),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _nameProblem == null ? _send : null,
        child: const Text('Send'),
      ),
    ],
  );
}
