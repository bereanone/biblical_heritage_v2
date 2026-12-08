import 'package:flutter/material.dart';

/// Keeps the PDF save action explicit on desktop, including export previews.
class PdfSaveCopyButton extends StatelessWidget {
  const PdfSaveCopyButton({
    super.key,
    required this.labeled,
    required this.saving,
    required this.edited,
    required this.exportPreview,
    required this.onSave,
  });

  final bool labeled, saving, edited, exportPreview;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final tooltip = edited
        ? 'Save edited PDF copy…'
        : exportPreview
        ? 'Save PDF…'
        : 'Save PDF copy…';
    final icon = Icon(saving ? Icons.hourglass_empty : Icons.save_outlined);
    if (!labeled) {
      return IconButton(tooltip: tooltip, onPressed: onSave, icon: icon);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Tooltip(
        message: tooltip,
        child: FilledButton.icon(
          onPressed: onSave,
          icon: icon,
          label: Text(
            saving
                ? 'Saving…'
                : exportPreview
                ? 'Save PDF…'
                : 'Save copy…',
          ),
        ),
      ),
    );
  }
}

/// The primary PDF workflow has one reading mode and one editing mode.
class PdfDocumentModeBar extends StatelessWidget {
  const PdfDocumentModeBar({
    super.key,
    required this.editing,
    required this.busy,
    required this.dirty,
    this.recovered = false,
    required this.placing,
    required this.onRead,
    required this.onEdit,
    required this.onCancelPlacement,
  });

  final bool editing, busy, dirty, placing, recovered;
  final VoidCallback onRead, onEdit, onCancelPlacement;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ToggleButtons(
            isSelected: [!editing, editing],
            borderRadius: BorderRadius.circular(5),
            constraints: const BoxConstraints(minWidth: 84, minHeight: 32),
            onPressed: busy
                ? null
                : (index) => index == 0 ? onRead() : onEdit(),
            children: const [Text('Read'), Text('Edit')],
          ),
          if (placing)
            TextButton(
              onPressed: busy ? null : onCancelPlacement,
              child: const Text('Cancel placement'),
            ),
          if (dirty)
            Text(
              recovered
                  ? 'Recovered unsaved PDF changes'
                  : 'Unsaved PDF changes',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
        ],
      ),
    ),
  );
}
