import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/journal/presentation/journal_file_menu.dart';

List<JournalMenuEntry> _entries(List<String> ran) {
  VoidCallback run(String name) => () => ran.add(name);
  return journalMenuEntries(
    hasDocument: true,
    canSaveToExisting: true,
    canPrint: true,
    busy: false,
    switching: false,
    onClose: run('close'),
    onMove: run('move'),
    onSaveToExisting: run('existing'),
    onSaveAs: run('saveAs'),
    onExport: run('export'),
    onPageSetup: run('pageSetup'),
    onPrint: run('print'),
    onHistory: run('history'),
    onDefaultFormat: run('format'),
  );
}

void main() {
  test('menu is grouped with Close Document alone at the bottom', () {
    final entries = _entries([]);
    expect(entries.map((entry) => entry.label), [
      'Save to Existing File…',
      'Save As…',
      'Export…',
      'Page Setup…',
      'Print…',
      'Move to Folder…',
      'Version History…',
      'Default Save Format…',
      'Close Document',
    ]);
    expect(entries.last.group, JournalMenuGroup.close);
  });

  testWidgets('File button opens the full menu inside a phone screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ran = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: JournalFileMenu(entries: _entries(ran), enabled: true),
          ),
        ),
      ),
    );
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    for (final label in ['Save to Existing File…', 'Default Save Format…']) {
      final rect = tester.getRect(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(MenuItemButton),
        ),
      );
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360), reason: '$label stays on screen');
    }
    expect(find.byType(Divider), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close Document'));
    await tester.pumpAndSettle();
    expect(ran, ['close']);
  });

  testWidgets('keyboard shortcuts run File commands', (tester) async {
    final commands = <JournalFileCommand>[];
    await tester.pumpWidget(
      MaterialApp(
        home: JournalFileShortcuts(
          onCommand: commands.add,
          child: const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    final modifier = JournalFileCommand.usesCommandKey
        ? LogicalKeyboardKey.meta
        : LogicalKeyboardKey.control;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(modifier);
    expect(commands, [
      JournalFileCommand.save,
      JournalFileCommand.saveAs,
      JournalFileCommand.print,
    ]);
  });
}
