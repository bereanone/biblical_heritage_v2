import 'package:flutter/material.dart';
import '../data/promises_repository.dart';
import 'add_promise_dialog.dart';

class ManagePromisesDialog extends StatefulWidget {
  const ManagePromisesDialog({super.key, required this.repository});
  final PromisesRepository repository;
  @override
  State<ManagePromisesDialog> createState() => _ManagePromisesDialogState();
}

class _ManagePromisesDialogState extends State<ManagePromisesDialog> {
  List<PromiseEntry> _entries = [];
  Set<int> _saved = {};
  String _title = 'My promises';
  bool _busy = true;
  bool _removed = false;
  String? _error;
  Future<void> Function()? _undo;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final title = await widget.repository.loadTitle();
      final saved = await widget.repository.loadSaved();
      final entries = _removed
          ? await widget.repository.loadRemoved()
          : (await widget.repository.loadAll())
                .where((e) => saved.contains(e.number))
                .toList();
      if (mounted) {
        setState(() {
          _title = title;
          _saved = saved;
          _entries = entries;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Your promises could not be loaded.';
          _busy = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The change could not be saved. Please try again.',
        );
      }
    }
    await _reload();
  }

  Future<void> _remove(PromiseEntry entry) => _run(() async {
    if (entry.number < 0) {
      await widget.repository.setPersonalRemoved(entry.number, true);
      _undo = () => widget.repository.setPersonalRemoved(entry.number, false);
    } else {
      await widget.repository.save({..._saved}..remove(entry.number));
      _undo = () async {
        await widget.repository.save({
          ...await widget.repository.loadSaved(),
          entry.number,
        });
      };
    }
  });
  Future<void> _edit(PromiseEntry entry) async {
    await showDialog<bool>(
      context: context,
      builder: (_) => AddPromiseDialog(
        text: entry.text,
        reference: entry.reference,
        lookupReference: entry.playbackReference,
        editEntry: entry,
        repository: widget.repository,
      ),
    );
    await _reload();
  }

  Future<void> _rename() async {
    final controller = TextEditingController(text: _title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name your promise list'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'List name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Save name'),
          ),
        ],
      ),
    );
    // Route exit animation can still read the controller in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (title != null && mounted) {
      await _run(() => widget.repository.saveTitle(title));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        Expanded(child: Text(_removed ? 'Recently removed' : _title)),
        if (!_removed)
          IconButton(
            tooltip: 'Rename promise list',
            onPressed: _busy ? null : _rename,
            icon: const Icon(Icons.drive_file_rename_outline),
          ),
      ],
    ),
    content: SizedBox(
      width: 520,
      height: 400,
      child: Column(
        children: [
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_undo != null)
            Row(
              children: [
                const Expanded(child: Text('Promise removed.')),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          await _undo!();
                          _undo = null;
                        }),
                  child: const Text('Undo'),
                ),
              ],
            ),
          Expanded(
            child: _busy
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                ? Center(
                    child: Text(
                      _removed
                          ? 'No removed promises.'
                          : 'Save a promise with the bookmark button, or add a Bible selection from Range Actions.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView(
                    children: [
                      for (final entry in _entries)
                        ListTile(
                          title: Text(entry.topic),
                          subtitle: Text(
                            '${entry.reference}\n${entry.text}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: _removed
                              ? null
                              : () => Navigator.pop(context, entry),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_removed && entry.number < 0)
                                IconButton(
                                  tooltip: 'Change category',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _edit(entry),
                                ),
                              IconButton(
                                tooltip: _removed
                                    ? 'Restore promise'
                                    : 'Remove from my promises',
                                icon: Icon(
                                  _removed
                                      ? Icons.restore
                                      : Icons.bookmark_remove_outlined,
                                ),
                                onPressed: () => _removed
                                    ? _run(
                                        () => widget.repository
                                            .setPersonalRemoved(
                                              entry.number,
                                              false,
                                            ),
                                      )
                                    : _remove(entry),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy
            ? null
            : () {
                setState(() {
                  _removed = !_removed;
                  _busy = true;
                  _undo = null;
                });
                _reload();
              },
        child: Text(_removed ? 'My promises' : 'Recently removed'),
      ),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}
