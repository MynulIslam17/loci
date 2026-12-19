import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:loci/core/services/app_config/app_config_service.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';

/// Plays chat voice notes and audio files through ONE player, so starting a
/// note stops the one before it, as in every messenger.
///
/// Bubbles listen to [state] and rebuild only when the note they show is the
/// active one.
class ChatAudioPlayback {
  ChatAudioPlayback._();
  static final ChatAudioPlayback instance = ChatAudioPlayback._();

  AudioPlayer? _player;
  final ValueNotifier<AudioPlaybackState> state = ValueNotifier(
    const AudioPlaybackState.idle(),
  );
  final List<StreamSubscription> _subs = [];

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final p = AudioPlayer();
    _subs
      ..add(p.positionStream.listen((pos) => _update(position: pos)))
      ..add(p.durationStream.listen((d) => _update(duration: d)))
      ..add(
        p.playerStateStream.listen((s) {
          if (s.processingState == ProcessingState.completed) {
            // Back to the start, paused, ready for another listen.
            p.pause();
            p.seek(Duration.zero);
            _update(playing: false, position: Duration.zero);
          } else {
            _update(
              playing: s.playing,
              loading:
                  s.processingState == ProcessingState.loading ||
                  s.processingState == ProcessingState.buffering,
            );
          }
        }),
      );
    _player = p;
    return p;
  }

  void _update({
    bool? playing,
    bool? loading,
    Duration? position,
    Duration? duration,
  }) {
    final s = state.value;
    if (s.key == null) return;
    state.value = s.copyWith(
      playing: playing,
      loading: loading,
      position: position,
      duration: duration,
    );
  }

  /// Plays [attachment], or pauses it if it is the one playing. [key] is the
  /// bubble's identity (message id + index).
  Future<void> toggle(String key, ChatAttachment attachment) async {
    final player = _ensurePlayer();
    final s = state.value;
    if (s.key == key) {
      if (s.playing) {
        await player.pause();
      } else {
        unawaited(player.play());
      }
      return;
    }
    await player.stop();
    state.value = AudioPlaybackState(
      key: key,
      playing: false,
      loading: true,
      position: Duration.zero,
      duration: ChatMediaService.voiceDuration(attachment),
    );
    try {
      // Download once, then play the local copy. Streaming WAV from object
      // storage stalls on iOS's player, and the cached file makes replays
      // instant and offline.
      final file = await ChatMediaService.localFileFor(attachment);
      if (state.value.key != key) return;
      await player.setFilePath(file.path);
      if (state.value.key != key) return; // another note was tapped meanwhile
      unawaited(player.play());
    } catch (e) {
      debugPrint('ChatAudioPlayback: $e');
      if (state.value.key == key) {
        state.value = AudioPlaybackState(key: key, error: true);
      }
    }
  }

  Future<void> seek(String key, Duration position) async {
    if (state.value.key != key) return;
    await _player?.seek(position);
  }

  /// Stops playback (leaving the chat, starting to record).
  Future<void> stop() async {
    await _player?.stop();
    state.value = const AudioPlaybackState.idle();
  }
}

@immutable
class AudioPlaybackState {
  const AudioPlaybackState({
    required this.key,
    this.playing = false,
    this.loading = false,
    this.error = false,
    this.position = Duration.zero,
    this.duration,
  });

  const AudioPlaybackState.idle()
    : key = null,
      playing = false,
      loading = false,
      error = false,
      position = Duration.zero,
      duration = null;

  final String? key;
  final bool playing;
  final bool loading;
  final bool error;
  final Duration position;
  final Duration? duration;

  AudioPlaybackState copyWith({
    bool? playing,
    bool? loading,
    Duration? position,
    Duration? duration,
  }) => AudioPlaybackState(
    key: key,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    error: error,
    position: position ?? this.position,
    duration: duration ?? this.duration,
  );
}

/// Records voice notes as 16 kHz mono WAV, or as m4a (AAC) once the server
/// turns on the `voice_m4a` flag.
///
/// WAV is the safe default: it is the one format the server has always
/// accepted that both iOS and Android record and play. At 16 kHz mono a
/// minute is ~1.9 MB. AAC at 32 kbps is ~240 KB a minute and plays on every
/// app version, so it is used as soon as `GET /config` says the server takes
/// `audio/mp4`. If an m4a upload is ever refused anyway, the uploader turns it
/// into WAV ([VoiceNoteConverter]) and sends it again.
class ChatVoiceRecorder {
  ChatVoiceRecorder();

  static const Duration maxDuration = Duration(minutes: 5);
  static const Duration minDuration = Duration(milliseconds: 800);

  final AudioRecorder _recorder = AudioRecorder();
  DateTime? _startedAt;
  String? _path;

  /// Normalised input level 0..1 for the live waveform.
  Stream<double> levels() => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 90))
      .map((a) => ((a.current + 50) / 50).clamp(0.0, 1.0));

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<void> start() async {
    await ChatAudioPlayback.instance.stop();
    final dir = await getTemporaryDirectory();
    final m4a = AppConfigService.maybe?.useM4aVoice ?? false;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    _path = '${dir.path}/voice_$stamp.${m4a ? 'm4a' : 'wav'}';
    await _recorder.start(
      RecordConfig(
        encoder: m4a ? AudioEncoder.aacLc : AudioEncoder.wav,
        // 16 kHz mono either way, so a refused m4a decodes straight back to
        // the WAV the server has always taken, with no resampling.
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 32000,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: _path!,
    );
    _startedAt = DateTime.now();
  }

  Duration get elapsed => _startedAt == null
      ? Duration.zero
      : DateTime.now().difference(_startedAt!);

  /// Stops and returns the recording, or null when it was too short to be
  /// a deliberate message.
  Future<(File, Duration)?> stop() async {
    final took = elapsed;
    final path = await _recorder.stop();
    _startedAt = null;
    final file = File(path ?? _path ?? '');
    if (!await file.exists()) return null;
    if (took < minDuration) {
      await _safeDelete(file);
      return null;
    }
    return (file, took > maxDuration ? maxDuration : took);
  }

  Future<void> cancel() async {
    _startedAt = null;
    try {
      await _recorder.cancel();
    } catch (_) {}
    final p = _path;
    if (p != null) await _safeDelete(File(p));
  }

  Future<void> dispose() async {
    if (await _recorder.isRecording()) await cancel();
    await _recorder.dispose();
  }

  static Future<void> _safeDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// Turns an m4a voice note into 16 kHz mono 16-bit WAV on the device
/// (AVFoundation on iOS, MediaCodec on Android), for a server that refuses
/// m4a.
abstract final class VoiceNoteConverter {
  static const MethodChannel _channel = MethodChannel('loci/audio');

  /// Writes the WAV next to [m4a] and returns it. Throws if the platform
  /// can't decode the file.
  static Future<File> m4aToWav(File m4a) async {
    final src = m4a.path;
    final dot = src.lastIndexOf('.');
    final out = '${dot > 0 ? src.substring(0, dot) : src}.wav';
    final written = await _channel.invokeMethod<String>('m4aToWav', {
      'input': src,
      'output': out,
    });
    final file = File(written ?? out);
    if (!await file.exists() || await file.length() <= 44) {
      throw const FileSystemException(
        'Voice note conversion produced no audio',
      );
    }
    return file;
  }
}
