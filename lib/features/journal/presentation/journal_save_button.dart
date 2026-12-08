import 'package:flutter/material.dart';

/// The same visible Save action remains available in both writing layouts.
class JournalSaveButton extends StatelessWidget {
  const JournalSaveButton({
    super.key,
    required this.enabled,
    required this.onSave,
  });
  final bool enabled;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      iconSize: 18,
    ),
    onPressed: enabled ? onSave : null,
    icon: const Icon(Icons.save_outlined),
    label: const Text('Save'),
  );
}
