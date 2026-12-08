import 'package:flutter/material.dart';

/// One choice on the startup legacy-data screen: a button with a short
/// explanation under it, followed by the gap before the next choice.
class LegacyDecisionOption extends StatelessWidget {
  const LegacyDecisionOption({
    super.key,
    required this.description,
    required this.button,
    this.isLast = false,
  });

  final String description;
  final Widget button;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          button,
          const SizedBox(height: 4),
          Text(
            description,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
