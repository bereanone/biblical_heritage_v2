import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/pdf/pdf_edit_history.dart';

Uint8List pdf(String value) => Uint8List.fromList('%PDF-1.7\n$value'.codeUnits);
void main() {
  test(
    'undo redo and recovery retain the original and branch edits correctly',
    () async {
      final root = await Directory.systemTemp.createTemp('pdf-edit-history-');
      addTearDown(() => root.delete(recursive: true));
      final source = await File(
        '${root.path}/original.pdf',
      ).writeAsBytes(pdf('original'));
      final drafts = Directory('${root.path}/drafts');
      final history = await PdfEditHistory.open(source, drafts, 'fixture');
      expect(history.dirty, false);
      expect(history.canUndo, false);
      await history.commit(pdf('first'));
      await history.commit(pdf('second'));
      expect(history.dirty, true);
      await history.undo();
      expect(await history.current.readAsBytes(), pdf('first'));
      final recovered = await PdfEditHistory.open(source, drafts, 'fixture');
      expect(recovered.dirty, true);
      expect(recovered.canRedo, true);
      await recovered.redo();
      expect(await recovered.current.readAsBytes(), pdf('second'));
      await recovered.markSaved();
      expect(recovered.dirty, false);
      await recovered.undo();
      await recovered.commit(pdf('branch'));
      expect(recovered.canRedo, false);
      expect(await source.readAsBytes(), pdf('original'));
      await recovered.discard();
      expect(await source.exists(), true);
      expect(await source.readAsBytes(), pdf('original'));
    },
  );
  test(
    'revision retention stays bounded and invalid bytes do not replace current PDF',
    () async {
      final root = await Directory.systemTemp.createTemp('pdf-edit-limit-');
      addTearDown(() => root.delete(recursive: true));
      final source = await File(
        '${root.path}/original.pdf',
      ).writeAsBytes(pdf('original'));
      final history = await PdfEditHistory.open(
        source,
        Directory('${root.path}/drafts'),
        'fixture',
      );
      for (var i = 0; i < 35; i++) await history.commit(pdf('revision $i'));
      expect(history.revisions.length, 25);
      expect(history.revisions.first, 0);
      final current = await history.current.readAsBytes();
      await expectLater(
        history.commit(Uint8List.fromList([0, 1, 2])),
        throwsFormatException,
      );
      expect(await history.current.readAsBytes(), current);
      expect(
        (await history.directory.list().toList())
            .whereType<File>()
            .where((f) => f.path.endsWith('.pdf'))
            .length,
        25,
      );
    },
  );
  test(
    'failed draft commit leaves the previous PDF revision selected',
    () async {
      final root = await Directory.systemTemp.createTemp('pdf-edit-failure-');
      addTearDown(() => root.delete(recursive: true));
      final source = await File(
        '${root.path}/original.pdf',
      ).writeAsBytes(pdf('original'));
      final history = await PdfEditHistory.open(
        source,
        Directory('${root.path}/drafts'),
        'fixture',
      );
      await history.commit(pdf('first'));
      final previous = history.current.path;
      await Directory('${history.directory.path}/history.next').create();
      await expectLater(
        history.commit(pdf('should not commit')),
        throwsA(isA<FileSystemException>()),
      );
      expect(history.current.path, previous);
      expect(await history.current.readAsBytes(), pdf('first'));
      expect(await source.readAsBytes(), pdf('original'));
    },
  );
}
