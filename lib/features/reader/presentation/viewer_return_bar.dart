import 'package:flutter/material.dart';

class ViewerReturnBar extends StatelessWidget {
  const ViewerReturnBar({
    super.key,
    required this.label,
    required this.dismissLabel,
    required this.onReturn,
    required this.onDismiss,
  });

  final String label;
  final String dismissLabel;
  final VoidCallback onReturn;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        Expanded(
          child: TextButton.icon(
            onPressed: onReturn,
            icon: const Icon(Icons.arrow_back),
            label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        IconButton(
          tooltip: dismissLabel,
          onPressed: onDismiss,
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}
