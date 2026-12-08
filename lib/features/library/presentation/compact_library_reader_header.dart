import 'package:flutter/material.dart';

bool usesCompactLibraryReader(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS &&
    MediaQuery.sizeOf(context).shortestSide < 600;

class CompactLibraryReaderHeader extends StatelessWidget {
  const CompactLibraryReaderHeader({
    super.key,
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.onSearch,
    required this.onLibrary,
    this.journal,
    this.menu,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;
  final VoidCallback? onSearch;
  final VoidCallback? onLibrary;
  final Widget? journal;
  final Widget? menu;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: backLabel,
        icon: const Icon(Icons.arrow_back),
        onPressed: onBack,
      ),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      IconButton(
        tooltip: 'Search',
        icon: const Icon(Icons.search),
        onPressed: onSearch,
      ),
      IconButton(
        tooltip: 'Library',
        icon: const Icon(Icons.library_books_outlined),
        onPressed: onLibrary,
      ),
      ?journal,
      ?menu,
    ],
  );
}
