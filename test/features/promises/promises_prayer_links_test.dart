import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/promises/data/promises_repository.dart';
import 'package:studybible2/features/promises/presentation/promise_prayer_text.dart';
import 'package:studybible2/features/promises/presentation/promises_dialog.dart';

Future<void> tapPrayerCitation(WidgetTester tester, String label) async {
  final finder = find.byType(PromisePrayerText);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final widget = tester.widget<PromisePrayerText>(finder);
  final state = tester.state<EditableTextState>(
    find.descendant(of: finder, matching: find.byType(EditableText)),
  );
  final rect = state.renderEditable.getLocalRectForCaret(
    TextPosition(offset: widget.text.indexOf(label) + 2),
  );
  await tester.tapAt(
    state.renderEditable.localToGlobal(rect.center + const Offset(2, 0)),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'semicolon citations retain source wording and inherit the book independently',
    () {
      const text = 'Thank You, Lord. (Ps. 136:23; 138:7)';
      final refs = promisePrayerCitations(text);
      expect(refs.map((r) => text.substring(r.start, r.end)), [
        'Ps. 136:23',
        '138:7',
      ]);
      expect(refs.map((r) => r.reference), ['Psalms 136:23', 'Psalms 138:7']);
      expect(promisePrayerCitations('Jude 24').single.reference, 'Jude 1:24');
      expect(
        promisePrayerCitations('John chapter 3').single.reference,
        'John 3:1',
      );
      expect(promisePrayerCitations('A prayer without a citation.'), isEmpty);
    },
  );

  testWidgets(
    'both source references are independent real inline tap targets',
    (tester) async {
      const text = 'Thank You, Lord. (Ps. 136:23; 138:7)';
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PromisePrayerText(text: text, onCitation: opened.add),
          ),
        ),
      );
      final selectable = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(selectable.textSpan!.toPlainText(), text);
      await tapPrayerCitation(tester, 'Ps. 136:23');
      await tapPrayerCitation(tester, '138:7');
      expect(opened, ['Psalms 136:23', 'Psalms 138:7']);
    },
  );

  for (final target in [
    ('Ps. 136:23', 'Psalms 136:23', 13623),
    ('138:7', 'Psalms 138:7', 13807),
  ]) {
    testWidgets(
      '${target.$1} opens its own passage and returns to the same prayer position',
      (tester) async {
        final rows =
            jsonDecode(File('assets/promises/promises.json').readAsStringSync())
                as List;
        final row =
            rows.firstWhere((r) => r['reference'] == 'Hosea 14:4') as Map;
        final originalPrayer = row['prayer'] as String;
        final settings = <String, String>{};
        final repository = PromisesRepository(
          loadContent: () async => jsonEncode([
            {...row, 'problem': '${row['problem']} ' * 30},
          ]),
          loadSetting: (key) async => settings[key],
          saveSetting: (key, value) async {
            settings[key] = value;
          },
        );
        PromiseReturnPosition? position;
        String? opened;
        int? block;
        late StateSetter update;
        Future<void> open(
          BuildContext context, {
          PromiseReturnPosition? returning,
        }) async {
          final selected = await showDialog<int>(
            context: context,
            builder: (_) => PromisesDialog(
              repository: repository,
              returnPosition: returning,
              onOpenPassage: (value) => update(() => position = value),
              resolvePassage: (reference) async {
                opened = reference;
                return target.$3;
              },
            ),
          );
          if (selected != null) update(() => block = selected);
        }

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Scaffold(
                  body: Column(
                    children: [
                      Text('Bible passage: $block'),
                      TextButton(
                        onPressed: () => open(context),
                        child: const Text('P'),
                      ),
                      if (position != null)
                        PromiseReturnBar(
                          position: position!,
                          onReturn: (saved) => open(context, returning: saved),
                          onDismiss: () => update(() => position = null),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.tap(find.text('P'));
        await tester.pumpAndSettle();
        await tapPrayerCitation(tester, target.$1);
        expect(opened, target.$2);
        expect(block, target.$3);
        expect(position!.number, row['promise_number']);
        expect(position!.reference, 'Hosea 14:4');
        expect(position!.scrollOffset, greaterThan(0));
        final offset = position!.scrollOffset;
        await tester.tap(find.text('Back to promise · Hosea 14:4'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<PromisePrayerText>(find.byType(PromisePrayerText)).text,
          originalPrayer,
        );
        final scroll = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        expect(scroll.controller!.offset, offset);
        expect(position, isNull);
        await tester.tap(find.byTooltip('Close promises'));
        await tester.pumpAndSettle();
        expect(find.byType(PromiseReturnBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
