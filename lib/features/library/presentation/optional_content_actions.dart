import 'package:flutter/material.dart';

import '../../../core/bootstrap/publisher_content.dart';
import 'download_ellen_white_library_screen.dart';
import 'import_pioneer_library_screen.dart';
import 'optional_library_download_card.dart';
import 'top_shelf_screen.dart';

/// The optional library download card, plus the Get actions in a core build.
/// Each action opens its own screen; the Bible and installed books never wait
/// on these.
class OptionalContentActions extends StatelessWidget {
  const OptionalContentActions({super.key, this.show});

  /// Tests pass true; the app shows these only in a core build.
  final bool? show;

  @override
  Widget build(BuildContext context) {
    if (!(show ?? PublisherContent.instance.coreOnly)) {
      return const OptionalLibraryDownloadCard();
    }
    void open(Widget screen) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => open(const TopShelfScreen()),
                icon: const Icon(Icons.auto_stories),
                label: const Text('Get Top Shelf'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => open(const DownloadEllenWhiteLibraryScreen()),
                icon: const Icon(Icons.library_books),
                label: const Text('Get Ellen White'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => open(const ImportPioneerLibraryScreen()),
                icon: const Icon(Icons.history_edu),
                label: const Text('Get Pioneers'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
