import 'package:flutter/material.dart';
import '../data/library_numbered_sections.dart';

/// Extra section labels are outside selectable source text and audio offsets.
class LibrarySectionDivider extends StatelessWidget {
  const LibrarySectionDivider({
    super.key,
    required this.section,
    required this.child,
    required this.color,
    required this.fontScale,
  });
  final LibraryNumberedSection section;
  final Widget child;
  final Color color;
  final double fontScale;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(color: color.withValues(alpha: .3)),
        const SizedBox(height: 22),
        Text(
          'SECTION ${section.roman}',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color.withValues(alpha: .75),
            fontSize: 14 * fontScale,
            fontWeight: FontWeight.w600,
            letterSpacing: 2,
          ),
        ),
        child,
      ],
    ),
  );
}
