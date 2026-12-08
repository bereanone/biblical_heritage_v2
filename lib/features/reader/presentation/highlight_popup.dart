import 'package:flutter/material.dart';

import '../../../core/theme/app_settings_service.dart';
import '../data/highlight_groups_repository.dart';
import '../data/highlights_repository.dart';
import 'markup_settings_screen.dart';
import 'reader_search_mode_picker.dart';
import 'viewer_search_dialog.dart';

Future<bool?> showHighlightPopup(
  BuildContext context, {
  required List<String> verseRefs,
  List<TokenHighlightSelection> tokenSelections =
      const <TokenHighlightSelection>[],
}) {
  final repository = HighlightsRepository();
  return showHighlightGroupPopup(
    context,
    referenceLabel: switch (verseRefs.length) {
      0 => 'Selected Bible text',
      1 => verseRefs.first,
      _ => '${verseRefs.first} - ${verseRefs.last}',
    },
    onApply: (group) => tokenSelections.isNotEmpty
        ? repository.applyHighlightToTokenRanges(
            groupId: group.id,
            selections: tokenSelections,
          )
        : repository.applyHighlightToVerseRefs(
            groupId: group.id,
            verseRefs: verseRefs,
          ),
    onRemove: () => tokenSelections.isNotEmpty
        ? repository.removeHighlightRanges(tokenSelections)
        : repository.removeHighlightsForVerseRefs(verseRefs),
  );
}

Future<bool?> showHighlightGroupPopup(
  BuildContext context, {
  required String referenceLabel,
  required Future<void> Function(HighlightGroupRecord) onApply,
  Future<void> Function()? onRemove,
  ReaderSearchMode initialReviewMode = ReaderSearchMode.bible,
}) => showDialog<bool>(
  context: context,
  builder: (_) => _HighlightPopup(
    referenceLabel: referenceLabel,
    onApply: onApply,
    onRemove: onRemove,
    initialReviewMode: initialReviewMode,
  ),
);

class _HighlightPopup extends StatefulWidget {
  const _HighlightPopup({
    required this.referenceLabel,
    required this.onApply,
    this.onRemove,
    required this.initialReviewMode,
  });

  final String referenceLabel;
  final Future<void> Function(HighlightGroupRecord) onApply;
  final Future<void> Function()? onRemove;
  final ReaderSearchMode initialReviewMode;

  @override
  State<_HighlightPopup> createState() => _HighlightPopupState();
}

class _HighlightPopupState extends State<_HighlightPopup> {
  final HighlightGroupsRepository _repository = HighlightGroupsRepository();

  bool _loading = true;
  bool _saving = false;
  int _groupLoadRevision = 0;
  List<HighlightGroupRecord> _groups = const <HighlightGroupRecord>[];
  int? _selectedGroupId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final groups = await _repository.loadGroups();
    final defaultId = await AppSettingsService.instance
        .loadDefaultHighlightGroupId();
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _groupLoadRevision++;
      _selectedGroupId =
          groups.where((group) => group.id == defaultId).firstOrNull?.id ??
          groups.firstOrNull?.id;
      _loading = false;
    });
  }

  Future<void> _apply() async {
    final group = _groups
        .where((group) => group.id == _selectedGroupId)
        .firstOrNull;
    if (group == null) return;
    await _save(() async {
      await widget.onApply(group);
      await AppSettingsService.instance.saveDefaultHighlightGroupId(group.id);
    });
  }

  Future<void> _save(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      debugPrint('Highlight change failed: $error');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the highlight change.')),
        );
      }
    }
  }

  Future<void> _browse() async {
    final groupId = _selectedGroupId;
    if (groupId == null) return;
    await showViewerSearchDialog(
      context,
      fontScale: 1,
      initialMode: widget.initialReviewMode,
      initialHighlightGroupId: groupId,
      startInHighlightMode: true,
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MarkupSettingsScreen(initialReviewMode: widget.initialReviewMode),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Apply Highlight'),
      content: _loading
          ? const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.referenceLabel,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                if (_groups.isEmpty) ...[
                  const Text('No highlight groups defined yet.'),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _saving ? null : _openSettings,
                    child: const Text('Edit Groups'),
                  ),
                ] else ...[
                  DropdownButtonFormField<int>(
                    key: ValueKey(_groupLoadRevision),
                    initialValue: _selectedGroupId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Highlight Group',
                      border: OutlineInputBorder(),
                    ),
                    items: _groups
                        .map(
                          (group) => DropdownMenuItem<int>(
                            value: group.id,
                            child: Row(
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: group.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    group.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _selectedGroupId = value),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: _saving ? null : _browse,
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('Browse Group'),
                      ),
                      TextButton(
                        onPressed: _saving ? null : _openSettings,
                        child: const Text('Edit Groups'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
      actions: [
        TextButton(
          onPressed: _saving || widget.onRemove == null
              ? null
              : () => _save(widget.onRemove!),
          child: const Text('Remove'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || _groups.isEmpty || _selectedGroupId == null
              ? null
              : _apply,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
