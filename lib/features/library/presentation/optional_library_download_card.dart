import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/bootstrap/publisher_content.dart';
import '../../../core/bootstrap/optional_publisher_download.dart';
import '../data/optional_library_installer.dart';

class OptionalLibraryDownloadCard extends StatefulWidget {
  const OptionalLibraryDownloadCard({super.key, this.onReady, this.queue});
  final VoidCallback? onReady;
  final OptionalPublisherDownload? queue;
  @override
  State<OptionalLibraryDownloadCard> createState() =>
      _OptionalLibraryDownloadCardState();
}

class _OptionalLibraryDownloadCardState
    extends State<OptionalLibraryDownloadCard> {
  late final _queue =
      widget.queue ?? PublisherContent.instance.optionalDownload;
  bool _wasReady = false;
  @override
  void initState() {
    super.initState();
    final queue = _queue;
    if (queue == null) return;
    if (widget.queue == null) {
      queue.onActivate ??= OptionalLibraryInstaller.install;
    }
    _wasReady = queue.ready;
    queue.addListener(_changed);
  }

  void _changed() {
    final ready = _queue!.ready;
    if (ready && !_wasReady) widget.onReady?.call();
    _wasReady = ready;
  }

  @override
  void dispose() {
    _queue?.removeListener(_changed);
    super.dispose();
  }

  String _size(int bytes) => bytes >= 1000000000
      ? '${(bytes / 1000000000).toStringAsFixed(1)} GB'
      : '${(bytes / 1000000).toStringAsFixed(1)} MB';
  bool get _isCurated => PublisherContent.instance.curatedTopShelf;

  String _status(OptionalDownloadPhase phase) => switch (phase) {
    OptionalDownloadPhase.available =>
      _isCurated
          ? 'Top Shelf books and audio'
          : 'Optional library books and audio',
    OptionalDownloadPhase.downloading =>
      'Downloading library in the background',
    OptionalDownloadPhase.installing => 'Preparing downloaded library…',
    OptionalDownloadPhase.paused => 'Library download paused',
    OptionalDownloadPhase.failed => 'Library download could not finish',
    OptionalDownloadPhase.ready =>
      _isCurated ? 'Top Shelf available offline' : 'Library available offline',
  };

  String _downloadLabel(OptionalPublisherDownload queue) {
    if (queue.requested) return 'Resume';
    return _isCurated ? 'Download Top Shelf' : 'Download library';
  }

  @override
  Widget build(BuildContext context) {
    final queue = _queue;
    if (queue == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: queue,
      builder: (context, _) {
        final phase = queue.phase;
        final title = _status(phase);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      queue.ready
                          ? Icons.offline_pin_outlined
                          : Icons.cloud_download_outlined,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(title)),
                    if (phase == OptionalDownloadPhase.downloading)
                      TextButton(
                        onPressed: queue.pause,
                        child: const Text('Pause'),
                      )
                    else if (!queue.running && !queue.ready)
                      TextButton(
                        onPressed: () => unawaited(queue.start()),
                        child: Text(_downloadLabel(queue)),
                      ),
                  ],
                ),
                if (queue.running) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: queue.progress),
                  const SizedBox(height: 6),
                  Text(
                    '${_size(queue.receivedBytes)} of ${_size(queue.totalBytes)}',
                  ),
                  const Text(
                    'You can continue reading while this downloads. Interrupted downloads can resume.',
                  ),
                ] else if (!queue.ready)
                  Text(
                    '${_size(queue.totalBytes)} optional download. Downloaded books and recordings work offline.',
                  ),
                if (phase == OptionalDownloadPhase.failed)
                  const Text(
                    'Check your connection and choose Resume. Completed files are kept.',
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
