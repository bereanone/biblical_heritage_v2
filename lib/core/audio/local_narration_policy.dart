import 'package:flutter/foundation.dart';

/// Playback uses saved recordings on every platform. Only saving a user note
/// may request speech creation; book playback never starts a synthesis job.
class LocalNarrationPolicy {
  static bool get savedPlaybackOnly => true;
  static bool get canGenerateBooks => false;
  static bool get limitsNotePreparation =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  static const maxMobileNoteCharacters = 1600;
  static const maxNoteChunkCharacters = 320;
  static double noteSynthesisSpeed(double speed) => 1;
}

class SavedAudioUnavailable implements Exception {
  const SavedAudioUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}
