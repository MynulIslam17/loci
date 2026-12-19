import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

enum ChatSound { voiceStart, voiceSend, voiceCancel }

/// Short UI sounds for the voice recorder (start, send, cancel).
///
/// Each sound has its own preloaded player so it plays without delay, and
/// none of them touches the audio session: a beep never pauses the user's
/// music or a voice message that's playing. Failures are silent; a missing
/// sound must never block recording.
class ChatSoundEffects {
  ChatSoundEffects._();
  static final ChatSoundEffects instance = ChatSoundEffects._();

  static const Map<ChatSound, String> _assets = {
    ChatSound.voiceStart: 'assets/sounds/voice_start.wav',
    ChatSound.voiceSend: 'assets/sounds/voice_send.wav',
    ChatSound.voiceCancel: 'assets/sounds/voice_cancel.wav',
  };

  /// Length of the start sound: recording begins after it, so the beep
  /// isn't captured in the voice note.
  static const Duration startSoundLength = Duration(milliseconds: 170);

  final Map<ChatSound, AudioPlayer> _players = {};
  final Map<ChatSound, Future<void>> _loading = {};

  AudioPlayer _player(ChatSound sound) {
    return _players.putIfAbsent(sound, () {
      final p = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      _loading[sound] = p
          .setAsset(_assets[sound]!)
          .then<void>((_) {})
          .catchError((Object e) => debugPrint('ChatSoundEffects: $e'));
      return p;
    });
  }

  /// Loads every sound ahead of time, so the first press isn't late.
  void preload() {
    for (final s in ChatSound.values) {
      _player(s);
    }
  }

  /// Plays [sound] from the start. Never throws.
  Future<void> play(ChatSound sound) async {
    try {
      final p = _player(sound);
      await _loading[sound];
      await p.seek(Duration.zero);
      unawaited(p.play().catchError((Object _) {}));
    } catch (e) {
      debugPrint('ChatSoundEffects: $e');
    }
  }
}
