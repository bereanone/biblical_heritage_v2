import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/input/dictation_text_field.dart';

void main() {
  testWidgets(
    'a phone search previews, then submits only the final phrase',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
      const codec = StandardMethodCodec();
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final controller = TextEditingController(text: 'grace OR old words');
      controller.selection = const TextSelection(
        baseOffset: 9,
        extentOffset: 18,
      );
      final submitted = <String>[];
      final changes = <String>[];

      Future<void> event(String name, Object value) async {
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(name, value)),
          (_) {},
        );
        await tester.pump();
      }

      Future<void> speech(String words, {bool finalResult = false}) => event(
        'textRecognition',
        jsonEncode({
          'resultType': finalResult ? 2 : 0,
          'alternates': [
            {'recognizedWords': words, 'confidence': 1.0},
          ],
        }),
      );

      Widget screen({required bool active}) => MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: DictationTextField(
              controller: controller,
              active: active,
              textInputAction: TextInputAction.search,
              onChanged: changes.add,
              decoration: InputDecoration(
                labelText: 'Search phrase',
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear),
                      onPressed: controller.clear,
                    ),
                    IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: () => submitted.add(controller.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(screen(active: true));
      await tester.tap(find.byTooltip('Dictate'));
      await tester.pump();
      await event('notifyStatus', 'listening');
      final options = calls
          .lastWhere((call) => call.method == 'listen')
          .arguments;
      expect(options['autoPunctuation'], isFalse);
      await speech('mercy and');
      expect(find.text('grace OR mercy and'), findsOneWidget);
      expect(controller.text, 'grace OR old words');
      expect(changes, isEmpty);
      expect(submitted, isEmpty);

      await tester.tap(find.byTooltip('Stop dictation'));
      await tester.pump();
      await speech('mercy and truth', finalResult: true);
      await event('notifyStatus', 'done');
      expect(controller.text, 'grace OR mercy and truth');
      expect(changes, ['grace OR mercy and truth']);
      expect(submitted, isEmpty);
      await tester.tap(find.byTooltip('Search'));
      expect(submitted, ['grace OR mercy and truth']);

      await tester.tap(find.byTooltip('Dictate'));
      await tester.pump();
      await event('notifyStatus', 'listening');
      await speech('discard this');
      await tester.pumpWidget(screen(active: false));
      await tester.pump();
      expect(calls.last.method, 'cancel');
      expect(controller.text, 'grace OR mercy and truth');
      expect(find.byTooltip('Stop dictation'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
