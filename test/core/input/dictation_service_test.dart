import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/input/dictation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'live dictation revises partial words across recognizer restarts and ignores cancelled results',
    () async {
      const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      final statuses = <DictationPhase>[];
      final previews = <String>[];
      final insertions = <String>[];
      final owner = Object();
      final service = DictationService.instance;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> toggle() => service.toggle(
        owner: owner,
        onStatus: (phase, _) => statuses.add(phase),
        onPreview: previews.add,
        onText: (text) async => insertions.add(text),
      );

      Future<void> notify(String name, Object data) async {
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(name, data)),
          (_) {},
        );
      }

      Future<void> words(String text, {required bool isFinal}) => notify(
        'textRecognition',
        jsonEncode({
          'resultType': isFinal ? 2 : 0,
          'alternates': [
            {'recognizedWords': text, 'confidence': 1.0},
          ],
        }),
      );

      expect(calls, isEmpty);
      await toggle();
      expect(calls, ['initialize', 'listen']);
      await notify('notifyStatus', 'listening');
      await words('partial', isFinal: false);
      expect(previews, ['partial']);
      expect(insertions, isEmpty);
      await words('The first sentence.', isFinal: true);
      await notify('notifyStatus', 'notListening');
      await notify('notifyStatus', 'done');
      expect(insertions, isEmpty);
      expect(statuses.last, DictationPhase.listening);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(calls, ['initialize', 'listen', 'listen']);
      await notify('notifyStatus', 'listening');
      await words('tentative', isFinal: false);
      await words('tentative', isFinal: false);
      expect(previews, [
        'partial',
        'The first sentence.',
        'The first sentence. tentative',
      ]);
      await toggle();
      expect(calls.last, 'stop');
      await words('Final words.', isFinal: true);
      await notify('notifyStatus', 'done');
      expect(insertions, ['The first sentence. Final words.']);
      expect(previews.last, insertions.single);
      expect(statuses.last, DictationPhase.idle);

      await toggle();
      await notify('notifyStatus', 'listening');
      await words('Discard this.', isFinal: false);
      await service.cancel(owner);
      expect(calls.last, 'cancel');
      await words('Late words.', isFinal: true);
      await notify('notifyStatus', 'done');
      expect(insertions, ['The first sentence. Final words.']);
      expect(previews.last, 'Discard this.');
      expect(statuses.last, DictationPhase.idle);
    },
  );
}
