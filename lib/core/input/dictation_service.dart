import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum DictationPhase { idle, starting, listening, finishing }

/// One microphone session at a time, with results scoped to its input field.
class DictationService {
  DictationService._();

  static final instance = DictationService._();
  final _speech = SpeechToText();
  _DictationSession? _active;

  static bool get supported =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  Future<void> toggle({
    required Object owner,
    required void Function(DictationPhase, String) onStatus,
    required ValueChanged<String> onPreview,
    required Future<void> Function(String) onText,
    bool autoPunctuation = true,
  }) async {
    final active = _active;
    if (active != null) {
      if (active.completing || active.cancelled) return;
      if (identical(active.owner, owner)) {
        switch (active.phase) {
          case DictationPhase.starting:
            await cancel(owner);
            break;
          case DictationPhase.listening:
            await _stop(active);
            break;
          case DictationPhase.idle:
          case DictationPhase.finishing:
            break;
        }
      } else {
        onStatus(DictationPhase.idle, 'Dictation is active in another field.');
      }
      return;
    }
    if (!supported) {
      onStatus(DictationPhase.idle, 'Use your keyboard’s dictation control.');
      return;
    }
    final session = _DictationSession(
      owner,
      onStatus,
      onPreview,
      onText,
      autoPunctuation,
    );
    _active = session;
    session.update(DictationPhase.starting, 'Preparing microphone…');
    await (session.startup = _start(session));
  }

  Future<void> _start(_DictationSession session) async {
    try {
      final available = await _speech.initialize(
        onStatus: _statusChanged,
        onError: _recognitionFailed,
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!_accepts(session)) return;
      if (!available) {
        await _finish(
          session,
          message: 'Check microphone and speech recognition permissions.',
        );
        return;
      }
      await _listen(session);
    } catch (_) {
      await _finish(session, message: 'Dictation could not start.');
    }
  }

  Future<void> _listen(_DictationSession session) async {
    if (!_accepts(session) || session.stopRequested) return;
    session.listenRequested = true;
    session.fallback = Timer(const Duration(seconds: 4), () {
      unawaited(_finish(session, message: 'Dictation could not start.'));
    });
    try {
      await _speech.listen(
        onResult: (result) {
          if (_accepts(session) && session.listenRequested) {
            final words = result.recognizedWords.trim();
            // Each result replaces the hypothesis for this segment.
            if (words.isNotEmpty && words != session.words) {
              session.words = words;
              session.onPreview(session.transcript);
            }
          }
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          autoPunctuation: session.autoPunctuation,
        ),
      );
    } catch (_) {
      await _finish(session, message: 'Dictation could not start.');
    }
  }

  bool _accepts(_DictationSession session) =>
      identical(_active, session) && !session.cancelled && !session.completing;

  void _statusChanged(String status) {
    final session = _active;
    if (session == null || !_accepts(session) || !session.listenRequested) {
      return;
    }
    switch (status) {
      case SpeechToText.listeningStatus:
        session.fallback?.cancel();
        session.fallback = null;
        session.waitingForResult = false;
        if (!session.stopRequested) {
          session.update(
            DictationPhase.listening,
            'Listening… Tap again to stop and edit.',
          );
        }
        break;
      case SpeechToText.notListeningStatus:
        _waitForResult(session);
        break;
      case SpeechToText.doneStatus:
        _segmentEnded(session);
        break;
    }
  }

  void _recognitionFailed(SpeechRecognitionError error) {
    final session = _active;
    if (session == null || !_accepts(session) || !session.listenRequested) {
      return;
    }
    if (error.errorMsg == 'error_no_match' ||
        error.errorMsg == 'error_speech_timeout') {
      _segmentEnded(session);
      return;
    }
    final message = switch (error.errorMsg) {
      'error_permission' =>
        'Allow microphone and speech recognition in Settings.',
      'error_network' || 'error_network_timeout' =>
        'The device’s speech service could not connect.',
      _ => 'The device’s speech service ended dictation.',
    };
    unawaited(_finish(session, message: message));
  }

  Future<void> _stop(_DictationSession session) async {
    session.stopRequested = true;
    session.update(DictationPhase.finishing, 'Finishing dictation…');
    try {
      await session.startup;
      if (!_accepts(session)) return;
      if (!session.listenRequested) {
        await _finish(session);
        return;
      }
      _waitForResult(session);
      await _speech.stop();
    } catch (_) {
      await _finish(
        session,
        message: 'The microphone could not finish dictation.',
      );
    }
  }

  void _waitForResult(_DictationSession session) {
    if (session.waitingForResult) return;
    session.waitingForResult = true;
    session.fallback?.cancel();
    session.fallback = Timer(const Duration(seconds: 3), () {
      _segmentEnded(session, resetEngine: true);
    });
  }

  void _segmentEnded(_DictationSession session, {bool resetEngine = false}) {
    if (!_accepts(session) || !session.listenRequested) return;
    session.listenRequested = false;
    session.waitingForResult = false;
    session.fallback?.cancel();
    session.fallback = null;
    if (session.words.isNotEmpty) {
      session.completed.add(session.words);
      session.words = '';
      session.emptySegments = 0;
    } else {
      session.emptySegments++;
    }
    if (session.stopRequested) {
      unawaited(_finish(session));
      return;
    }
    if (session.emptySegments >= 2) {
      unawaited(
        _finish(session, message: 'No words heard. Tap Dictate to try again.'),
      );
      return;
    }
    session.startup = _continueListening(session, resetEngine: resetEngine);
  }

  Future<void> _continueListening(
    _DictationSession session, {
    required bool resetEngine,
  }) async {
    try {
      if (resetEngine) await _speech.cancel();
      // Give terminal callbacks from the completed recognizer time to settle.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await _listen(session);
    } catch (_) {
      await _finish(
        session,
        message: 'The device’s speech service ended dictation.',
      );
    }
  }

  Future<void> _finish(_DictationSession session, {String? message}) async {
    if (!_accepts(session)) return;
    session.completing = true;
    session.fallback?.cancel();
    var feedback = message ?? 'No words heard. Tap Dictate to try again.';
    try {
      if (_speech.isListening || (session.listenRequested && message != null)) {
        await _speech.cancel();
      }
      final words = session.transcript;
      if (words.isNotEmpty && !session.cancelled) {
        await session.onText(words);
        feedback = message == null
            ? 'Dictation added.'
            : 'Dictation ended early. The recognized words were added.';
      }
    } catch (_) {
      feedback = 'Dictation could not be added to this field.';
    } finally {
      _active = null;
      session.update(
        DictationPhase.idle,
        session.cancelled ? 'Dictation stopped.' : feedback,
      );
    }
  }

  Future<void> cancel(Object owner) async {
    final session = _active;
    if (session == null ||
        !identical(session.owner, owner) ||
        session.cancelled) {
      return;
    }
    session.cancelled = true;
    session.fallback?.cancel();
    try {
      await session.startup;
      if (session.listenRequested && !session.completing) {
        await _speech.cancel();
      }
    } catch (_) {
      // Disposing an editor must release the session even if the service fails.
    } finally {
      if (identical(_active, session) && !session.completing) {
        _active = null;
        session.update(DictationPhase.idle, 'Dictation stopped.');
      }
    }
  }
}

class _DictationSession {
  _DictationSession(
    this.owner,
    this.onStatus,
    this.onPreview,
    this.onText,
    this.autoPunctuation,
  );

  final Object owner;
  final void Function(DictationPhase, String) onStatus;
  final ValueChanged<String> onPreview;
  final Future<void> Function(String) onText;
  final bool autoPunctuation;
  late Future<void> startup;
  var phase = DictationPhase.starting;
  String words = '';
  final completed = <String>[];
  Timer? fallback;
  int emptySegments = 0;
  bool listenRequested = false;
  bool waitingForResult = false;
  bool stopRequested = false;
  bool cancelled = false;
  bool completing = false;

  String get transcript =>
      [...completed, if (words.isNotEmpty) words].join(' ');

  void update(DictationPhase phase, String message) {
    this.phase = phase;
    onStatus(phase, message);
  }
}
