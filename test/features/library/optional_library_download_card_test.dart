import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/bootstrap/optional_publisher_download.dart';
import 'package:studybible2/features/library/presentation/optional_library_download_card.dart';

// The actual filesystem/HTTP queue is tested separately. This controlled queue
// isolates button wiring and narrow-screen layout from the widget fake clock.
class ControlledQueue extends OptionalPublisherDownload {
  ControlledQueue()
    : super(
        config: {
          'files': {
            'assets/book': ['a' * 64, 3],
          },
          'base': 'https://fixture.example/',
        },
        directory: Directory('unused-widget-fixture'),
        onVerified: (_) {},
      );

  int starts = 0;
  int pauses = 0;
  @override
  Future<void> start() async {
    starts++;
    requested = true;
    receivedBytes = 1;
    phase = OptionalDownloadPhase.downloading;
    notifyListeners();
  }

  @override
  void pause() {
    pauses++;
    phase = OptionalDownloadPhase.paused;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'a phone can keep reading during an optional download and pause it',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final queue = ControlledQueue();
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                OptionalLibraryDownloadCard(queue: queue),
                TextButton(
                  onPressed: () => reads++,
                  child: const Text('Read Bible'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Download library'), findsOneWidget);
      await tester.tap(find.text('Download library'));
      await tester.pump();
      expect(queue.starts, 1);
      expect(find.text('Pause'), findsOneWidget);
      await tester.tap(find.text('Read Bible'));
      expect(reads, 1);
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(queue.pauses, 1);
      expect(find.text('Resume'), findsOneWidget);
      await tester.tap(find.text('Resume'));
      await tester.pump();
      expect(queue.starts, 2);
      expect(find.text('Pause'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      queue.dispose();
    },
  );
}
