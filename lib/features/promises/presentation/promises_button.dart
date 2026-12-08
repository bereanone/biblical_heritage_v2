import 'package:flutter/material.dart';

import '../../../core/theme/reader_toolbar_badge.dart';

class PromisesButton extends StatelessWidget {
  const PromisesButton({super.key, required this.onPressed, this.extent});
  final VoidCallback onPressed;
  final double? extent;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'God’s Promises for You',
    onPressed: onPressed,
    constraints: extent == null
        ? null
        : BoxConstraints.tightFor(width: extent, height: extent),
    padding: extent == null ? null : EdgeInsets.zero,
    icon: const ReaderToolbarBadge(child: Text('P')),
  );
}
