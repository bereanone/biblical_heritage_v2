import 'package:flutter/material.dart';

import '../data/elibrary_setup_job.dart';
import 'elibrary_setup_screen.dart';

/// A compact way to get back to the active download from the main screens.
class ELibraryDownloadIndicator extends StatelessWidget {
  const ELibraryDownloadIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final job = ELibrarySetupJob.instance;
    return ListenableBuilder(
      listenable: job,
      builder: (context, _) {
        if (!job.running) return const SizedBox.shrink();
        final progress = job.progress;
        final total = job.preparingBooks
            ? job.preparationTotal
            : progress?.totalPlannedCount ?? 0;
        final done = job.preparingBooks
            ? job.preparedCount
            : progress?.completedCount ?? 0;
        final value = total == 0 ? null : (done / total).clamp(0.0, 1.0);
        final label = job.cancelled
            ? 'Stopping download…'
            : job.preparingBooks
            ? 'Preparing books'
            : 'Downloading books';
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const ELibrarySetupScreen()),
            ),
            icon: SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(value: value, strokeWidth: 2),
            ),
            label: Text(
              value == null ? label : '$label · ${(value * 100).round()}%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      },
    );
  }
}
