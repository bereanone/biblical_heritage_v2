import 'package:flutter/material.dart';
import '../../../core/bootstrap/publisher_content.dart';

import '../data/library_catalog_service.dart';
import '../data/top_shelf_catalog.dart';
import '../data/top_shelf_downloads.dart';
import 'library_book_reader_screen.dart';
import 'optional_library_download_card.dart';

/// Lists the reviewed Top Shelf editions. Downloads keep going while the
/// reader is used; they pause if the OS suspends or closes the app and
/// continue from the saved partial file next time.
class TopShelfScreen extends StatefulWidget {
  const TopShelfScreen({super.key, TopShelfDownloads? downloads})
    : _downloads = downloads;

  final TopShelfDownloads? _downloads;

  @override
  State<TopShelfScreen> createState() => _TopShelfScreenState();
}

class _TopShelfScreenState extends State<TopShelfScreen> {
  late final downloads = widget._downloads ?? TopShelfDownloads.instance;

  bool get _useCompletePackage =>
      widget._downloads == null && PublisherContent.instance.coreOnly;

  @override
  void initState() {
    super.initState();
    if (!_useCompletePackage &&
        downloads.catalog == null &&
        !downloads.loading) {
      downloads.load();
    }
  }

  Future<void> _open(String id) async {
    final item = await LibraryCatalogService.instance.loadItemById(id);
    if (!mounted || item == null) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryBookReaderScreen(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_useCompletePackage) return _completePackage();
    return _epubPreview();
  }

  Widget _completePackage() => Scaffold(
    appBar: AppBar(title: const Text('Get Top Shelf')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (PublisherContent.instance.curatedTopShelf)
            const OptionalLibraryDownloadCard()
          else
            const Text('The complete Top Shelf download is being prepared.'),
        ],
      ),
    ),
  );

  Widget _epubPreview() => Scaffold(
    appBar: AppBar(title: const Text('Get Top Shelf')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListenableBuilder(
            listenable: downloads,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Approved Top Shelf editions download while the app is '
                  'open, including while you read. If your device pauses or '
                  'closes the app, a download stops and continues from where '
                  'it left off the next time you open this screen.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Recordings: none are cleared for download with these '
                  'books yet.',
                ),
                const SizedBox(height: 12),
                if (downloads.loading) const LinearProgressIndicator(),
                if (downloads.catalogProblem case final problem?)
                  ListTile(
                    leading: const Icon(Icons.cloud_off),
                    title: Text(problem),
                    trailing: TextButton(
                      onPressed: downloads.load,
                      child: const Text('Try Again'),
                    ),
                  ),
                for (final entry in downloads.progress.entries)
                  if (entry.value.stage == TopShelfStage.installed &&
                      downloads.catalog == null)
                    ListTile(
                      title: Text(entry.key),
                      subtitle: const Text('Installed'),
                      trailing: TextButton(
                        onPressed: () => _open(entry.value.libraryItemId!),
                        child: const Text('Open'),
                      ),
                    ),
                for (final book
                    in downloads.catalog?.books ?? const <TopShelfBook>[])
                  _row(book),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _row(TopShelfBook book) {
    final state = downloads.progress[book.id];
    final mb = (book.bytes / 1e6).toStringAsFixed(book.bytes < 1e7 ? 1 : 0);
    final (String subtitle, Widget? trailing) = switch (state?.stage) {
      _ when !book.available => (book.unavailableReason!, null),
      TopShelfStage.installed => (
        'Installed — available offline',
        TextButton(
          onPressed: () => _open(state!.libraryItemId!),
          child: const Text('Open'),
        ),
      ),
      TopShelfStage.downloading => (
        'Downloading ${(state!.received / 1e6).toStringAsFixed(1)} of '
            '${(state.total / 1e6).toStringAsFixed(1)} MB',
        null,
      ),
      TopShelfStage.importing => ('Preparing for reading…', null),
      TopShelfStage.queued => ('Waiting to download', null),
      TopShelfStage.failed => (
        state!.message ?? 'Paused',
        TextButton(onPressed: downloads.resume, child: const Text('Resume')),
      ),
      null => (
        '$mb MB',
        TextButton(
          onPressed: () => downloads.request(book),
          child: const Text('Get'),
        ),
      ),
    };
    final fraction =
        state?.stage == TopShelfStage.downloading && state!.total > 0
        ? state.received / state.total
        : null;
    return ListTile(
      title: Text(book.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text([book.author, subtitle].where((s) => s.isNotEmpty).join(' · ')),
          if (fraction != null) LinearProgressIndicator(value: fraction),
        ],
      ),
      trailing: trailing,
    );
  }
}
