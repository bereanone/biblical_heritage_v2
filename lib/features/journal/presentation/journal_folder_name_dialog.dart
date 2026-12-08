import 'package:flutter/material.dart';

/// Names a new Journal folder or renames an existing one.
class JournalFolderNameDialog extends StatefulWidget {
  const JournalFolderNameDialog({
    super.key,
    this.currentName,
    required this.save,
  });

  final String? currentName;
  final Future<void> Function(String) save;

  @override
  State<JournalFolderNameDialog> createState() =>
      _JournalFolderNameDialogState();
}

class _JournalFolderNameDialogState extends State<JournalFolderNameDialog> {
  late String name = widget.currentName ?? '';
  String? error;
  bool saving = false;

  Future<void> _save() async {
    if (saving || name.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      await widget.save(name);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error =
              'Could not save this folder. Check whether the name is already in use.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.currentName == null ? 'New folder' : 'Rename folder'),
    content: TextFormField(
      initialValue: name,
      autofocus: true,
      maxLength: 80,
      enabled: !saving,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(labelText: 'Folder name', errorText: error),
      onChanged: (value) => setState(() {
        name = value;
        error = null;
      }),
      onFieldSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: saving || name.trim().isEmpty ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}
