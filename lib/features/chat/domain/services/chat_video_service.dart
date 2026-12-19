import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';

/// Shrinks chat videos before they are uploaded, the way messengers do.
///
/// Phone cameras record at 15–50 Mbit/s; a chat video at 960×540 looks the
/// same on a phone screen at a fraction of the size, so a 38 MB clip goes out
/// as roughly 4–8 MB. That is what makes sending fast on a mobile uplink.
///
/// The native compressor handles one video at a time, so jobs are queued.
class ChatVideoCompressor {
  ChatVideoCompressor._();
  static final ChatVideoCompressor instance = ChatVideoCompressor._();

  /// Below this a clip is already small enough to send as it is.
  static const int minBytesWorthCompressing = 3 * 1024 * 1024;

  /// The compressed copy is used only if it saves at least this much.
  static const double maxKeptRatio = 0.85;

  Future<void> _queue = Future.value();

  /// Compresses [source] and returns the smaller copy, or `null` when the
  /// original should be sent instead (already small, or no real saving).
  ///
  /// [onProgress] reports 0..1. Completing [cancel] stops the job and makes
  /// it throw [ChatVideoCancelled]. Throws on a native failure.
  Future<File?> compress(
    File source, {
    required void Function(double progress) onProgress,
    required Future<void> cancel,
  }) {
    final job = _queue.then(
      (_) => _compress(source, onProgress: onProgress, cancel: cancel),
    );
    // The next job waits for this one, whatever its outcome.
    _queue = job.then((_) {}, onError: (_) {});
    return job;
  }

  Future<File?> _compress(
    File source, {
    required void Function(double progress) onProgress,
    required Future<void> cancel,
  }) async {
    var cancelled = false;
    var running = false;
    unawaited(
      cancel.then((_) async {
        cancelled = true;
        // Only stop the native job while it is this one: a late cancel must
        // not stop the next queued video.
        if (running) await VideoCompress.cancelCompression();
      }),
    );
    // Give an already-completed cancel a turn to land.
    await Future<void>.delayed(Duration.zero);
    if (cancelled) throw const ChatVideoCancelled();

    final originalSize = await source.length();
    if (originalSize < minBytesWorthCompressing) return null;

    final subscription = VideoCompress.compressProgress$.subscribe(
      (percent) => onProgress((percent / 100).clamp(0.0, 1.0)),
    );
    try {
      onProgress(0);
      running = true;
      final info = await VideoCompress.compressVideo(
        source.path,
        quality: VideoQuality.Res960x540Quality,
        includeAudio: true,
      );
      if (cancelled || info == null || info.isCancel == true) {
        await _deleteQuietly(info?.path);
        throw const ChatVideoCancelled();
      }
      final path = info.path;
      if (path == null) return null;
      final out = File(path);
      if (!await out.exists()) return null;
      final size = await out.length();
      if (size == 0 || size > originalSize * maxKeptRatio) {
        await _deleteQuietly(path);
        return null;
      }
      onProgress(1);
      return out;
    } finally {
      running = false;
      subscription.unsubscribe();
    }
  }

  static Future<void> _deleteQuietly(String? path) async {
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// The user cancelled while the video was being compressed.
class ChatVideoCancelled implements Exception {
  const ChatVideoCancelled();
}

/// Poster frames for chat videos, cached on disk.
///
/// Works for my own videos (from the local file) and for received ones (from
/// the URL: the native APIs read only the bytes they need for one frame, not
/// the whole video). Cached by URL once sent, so each poster is made once.
class ChatVideoThumbnails {
  ChatVideoThumbnails._();

  static final Map<String, Future<File?>> _pending = {};
  static final Map<String, File> _ready = {};

  /// Already-made poster, for a flicker-free first frame on rebuild.
  static File? cached(ChatAttachment a) => _ready[_key(a)];

  /// Poster for [a], or `null` if none can be made.
  static Future<File?> forAttachment(ChatAttachment a) {
    final key = _key(a);
    if (key.isEmpty) return Future.value();
    final ready = _ready[key];
    if (ready != null) return Future.value(ready);
    return _pending.putIfAbsent(key, () async {
      try {
        final file = await _make(a, key);
        if (file != null) _ready[key] = file;
        return file;
      } finally {
        _pending.remove(key);
      }
    });
  }

  static String _key(ChatAttachment a) =>
      a.url.isNotEmpty ? a.url : (a.localPath ?? '');

  static Future<File?> _make(ChatAttachment a, String key) async {
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/chat_thumbs',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final target = File(
      '${dir.path}/${sha1.convert(key.codeUnits).toString()}.jpg',
    );
    if (await target.exists() && await target.length() > 0) return target;

    final source = ChatLocalPaths.resolve(a.localPath) ?? a.url;
    if (source.isEmpty) return null;
    try {
      final Uint8List? bytes = await VideoThumbnail.thumbnailData(
        video: source,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 480,
        quality: 70,
      );
      if (bytes == null || bytes.isEmpty) return null;
      await target.writeAsBytes(bytes, flush: true);
      return target;
    } catch (e) {
      debugPrint('Video thumbnail failed for $source: $e');
      return null;
    }
  }
}
