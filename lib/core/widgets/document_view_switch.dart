import 'package:flutter/material.dart';

enum DocumentViewMode { read, edit }

/// The same visible mode control remains available in both document views.
class DocumentViewSwitch extends StatelessWidget {
  const DocumentViewSwitch({
    super.key,
    required this.mode,
    this.onRead,
    this.onEdit,
    this.busy = false,
  });
  final DocumentViewMode mode;
  final VoidCallback? onRead, onEdit;
  final bool busy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: ToggleButtons(
      constraints: const BoxConstraints(minHeight: 32, minWidth: 66),
      borderRadius: BorderRadius.circular(6),
      isSelected: [
        mode == DocumentViewMode.read,
        mode == DocumentViewMode.edit,
      ],
      onPressed: busy
          ? null
          : (index) => (index == 0 ? onRead : onEdit)?.call(),
      children: [
        for (final item in [
          (Icons.chrome_reader_mode_outlined, 'Read'),
          (Icons.edit_outlined, 'Edit'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.$1, size: 16),
                const SizedBox(width: 5),
                Text(item.$2, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
      ],
    ),
  );
}
