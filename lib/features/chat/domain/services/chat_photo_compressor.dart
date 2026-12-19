import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Chat photos sized the way messengers send them: longest side at most
/// [maxSide] px, JPEG around quality 70, normally 300–500 KB, so a photo
/// uploads in about a second on mobile data.
///
/// HEIC becomes JPEG, EXIF rotation is applied to the pixels, and all
/// metadata (including GPS location) is dropped.
///
/// The native encoder only understands "shorter side at least N" (it never
/// upscales), so this runs in two passes: the first decodes, rotates and
/// shrinks roughly; the second reads the real size from the JPEG header and
/// scales so the longest side lands exactly on [maxSide].
class ChatPhotoCompressor {
  ChatPhotoCompressor._();

  static const int maxSide = 1600;
  static const int targetBytes = 600 * 1024;
  static const int startQuality = 70;
  static const int minQuality = 50;
  static const int qualityStep = 5;

  /// Compresses the photo at [path]. Returns `null` when the platform can't
  /// decode it (the caller falls back to the general-purpose preparer).
  static Future<ChatPhotoResult?> compress(String path) async {
    final watch = Stopwatch()..start();
    final originalBytes = await File(path).length();

    // Pass 1: decode (HEIC included), rotate, strip metadata, shrink so the
    // shorter side is at most maxSide. Near-lossless: pass 2 sets quality.
    final normalised = await _encode(
      () => FlutterImageCompress.compressWithFile(
        path,
        minWidth: maxSide,
        minHeight: maxSide,
        quality: 95,
        format: CompressFormat.jpeg,
        keepExif: false,
        autoCorrectionAngle: true,
      ),
    );
    if (normalised == null) return null;
    return _finish(normalised, originalBytes, watch);
  }

  /// Same as [compress] for bytes already in memory (picker fallback).
  static Future<ChatPhotoResult?> compressBytes(Uint8List bytes) async {
    final watch = Stopwatch()..start();
    final normalised = await _encode(
      () => FlutterImageCompress.compressWithList(
        bytes,
        minWidth: maxSide,
        minHeight: maxSide,
        quality: 95,
        format: CompressFormat.jpeg,
        keepExif: false,
        autoCorrectionAngle: true,
      ),
    );
    if (normalised == null) return null;
    return _finish(normalised, bytes.length, watch);
  }

  static Future<ChatPhotoResult?> _finish(
    Uint8List normalised,
    int originalBytes,
    Stopwatch watch,
  ) async {
    final size = jpegSize(normalised);
    if (size == null) return null;
    final (w, h) = size;
    final long = math.max(w, h);
    final short = math.min(w, h);
    // Shorter side that puts the longer side on maxSide (never upscale).
    final targetShort = long > maxSide
        ? (short * maxSide / long).round()
        : short;

    // Pass 2: final size, stepping quality down until it fits.
    Uint8List? best;
    for (var q = startQuality; q >= minQuality; q -= qualityStep) {
      final out = await _encode(
        () => FlutterImageCompress.compressWithList(
          normalised,
          minWidth: targetShort,
          minHeight: targetShort,
          quality: q,
          format: CompressFormat.jpeg,
          keepExif: false,
          autoCorrectionAngle: false, // already upright after pass 1
        ),
      );
      if (out == null) break;
      best = out;
      if (out.length <= targetBytes) break;
    }
    best ??= normalised;

    final finalSize = jpegSize(best) ?? (w, h);
    final result = ChatPhotoResult(
      bytes: best,
      width: finalSize.$1,
      height: finalSize.$2,
      originalBytes: originalBytes,
      elapsed: watch.elapsed,
    );
    if (!kReleaseMode) debugPrint('CHAT_PHOTO $result');
    return result;
  }

  static Future<Uint8List?> _encode(Future<List<int>?> Function() run) async {
    try {
      final out = await run();
      if (out == null || out.isEmpty) return null;
      final bytes = out is Uint8List ? out : Uint8List.fromList(out);
      return jpegSize(bytes) == null ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Pixel size from a JPEG's SOF header, or `null` if it isn't a JPEG.
  @visibleForTesting
  static (int, int)? jpegSize(Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      // Standalone markers carry no length.
      if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      if (marker == 0xFF) {
        i++;
        continue;
      }
      final length = (b[i + 2] << 8) | b[i + 3];
      final isSof =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof) {
        final h = (b[i + 5] << 8) | b[i + 6];
        final w = (b[i + 7] << 8) | b[i + 8];
        return (w > 0 && h > 0) ? (w, h) : null;
      }
      if (marker == 0xDA) return null; // image data reached without a SOF
      i += 2 + length;
    }
    return null;
  }

  /// Pixel size from a PNG's IHDR, or `null` if it isn't a PNG.
  static (int, int)? pngSize(Uint8List b) {
    if (b.length < 24 ||
        b[0] != 0x89 ||
        b[1] != 0x50 ||
        b[2] != 0x4E ||
        b[3] != 0x47) {
      return null;
    }
    int be(int o) =>
        (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
    return (be(16), be(20));
  }
}

class ChatPhotoResult {
  const ChatPhotoResult({
    required this.bytes,
    required this.width,
    required this.height,
    required this.originalBytes,
    required this.elapsed,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int originalBytes;
  final Duration elapsed;

  @override
  String toString() =>
      '${(originalBytes / 1024).round()} KB → ${(bytes.length / 1024).round()} KB, '
      '${width}x$height, ${elapsed.inMilliseconds} ms';
}
