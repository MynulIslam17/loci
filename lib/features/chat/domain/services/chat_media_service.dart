import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/utils/image_upload_preparer.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_photo_compressor.dart';

/// Why a picked file can't be sent. [message] is user-facing.
class ChatMediaException implements Exception {
  const ChatMediaException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A file staged for sending: copied into app storage (picker temp paths can
/// vanish on iOS before a retry), validated, and typed for the server.
class StagedAttachment {
  const StagedAttachment({
    required this.file,
    required this.name,
    required this.mimeType,
    required this.kind,
    required this.size,
    this.durationMs,
  });

  final File file;
  final String name;
  final String mimeType;
  final String kind;
  final int size;
  final int? durationMs;

  /// The optimistic bubble's attachment until the server's copy arrives.
  ChatAttachment toLocalAttachment() => ChatAttachment(
    url: '',
    type: kind,
    originalName: name,
    mimeType: mimeType,
    size: size,
    localPath: file.path,
    durationMs: durationMs,
  );
}

/// Picking, validating, staging and caching chat media.
///
/// The allowed types mirror the backend's upload filter
/// (`Marcel-Backend/src/middlewares/upload.middleware.ts`): anything else is
/// refused there with a 400, so it is refused here first, with a clear reason.
class ChatMediaService {
  ChatMediaService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  /// Server limits: 50 MB per file, 10 files per message.
  static const int maxFileBytes = 50 * 1024 * 1024;
  static const int maxFilesPerMessage = 10;

  /// Videos are compressed before upload, so a larger original is accepted
  /// here; the 50 MB server limit is checked again after compression.
  static const int maxSourceVideoBytes = 1024 * 1024 * 1024;

  static const Map<String, String> _allowedMime = {
    'image/jpeg': AttachmentKind.image,
    'image/png': AttachmentKind.image,
    'image/gif': AttachmentKind.image,
    'image/webp': AttachmentKind.image,
    'video/mp4': AttachmentKind.video,
    'video/webm': AttachmentKind.video,
    'video/quicktime': AttachmentKind.video,
    'audio/mpeg': AttachmentKind.audio,
    'audio/ogg': AttachmentKind.audio,
    'audio/wav': AttachmentKind.audio,
    'audio/webm': AttachmentKind.audio,
    // Voice notes once the server's `voice_m4a` flag is on.
    'audio/mp4': AttachmentKind.audio,
    'application/pdf': AttachmentKind.document,
    'application/msword': AttachmentKind.document,
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
        AttachmentKind.document,
    'application/vnd.ms-excel': AttachmentKind.document,
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
        AttachmentKind.document,
    'text/plain': AttachmentKind.document,
    'application/zip': AttachmentKind.document,
  };

  /// Extensions offered by the document picker.
  static const List<String> documentExtensions = [
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'zip', 'mp3', 'wav', 'ogg', //
  ];

  /// Names the mime package spells differently from the server's filter.
  static const Map<String, String> _mimeAliases = {
    'audio/x-wav': 'audio/wav',
    'audio/wave': 'audio/wav',
    'audio/vnd.wave': 'audio/wav',
    'audio/mp3': 'audio/mpeg',
    'audio/x-m4a': 'audio/mp4',
    'audio/m4a': 'audio/mp4',
    'application/x-zip-compressed': 'application/zip',
    'image/jpg': 'image/jpeg',
  };

  // ── Picking ───────────────────────────────────────────────────────────────

  /// Photos and videos from the library (multi-select), already staged.
  ///
  /// [onPicked] fires as soon as the system picker closes, before the slower
  /// compressing and copying, so the UI can show that it is working.
  Future<List<StagedAttachment>> pickMedia({
    int limit = maxFilesPerMessage,
    VoidCallback? onPicked,
  }) async {
    final picked = await _picker.pickMultipleMedia(limit: limit);
    if (picked.isEmpty) return const [];
    onPicked?.call();
    if (picked.length > limit) {
      throw ChatMediaException('You can send up to $limit items at a time.');
    }
    return Future.wait(
      picked.map((x) {
        final mime = lookupMimeType(x.path) ?? x.mimeType ?? '';
        return mime.startsWith('video/')
            ? stageFile(File(x.path), name: x.name)
            : _stageImage(x);
      }),
    );
  }

  /// One photo from the camera.
  Future<StagedAttachment?> takePhoto({VoidCallback? onPicked}) async {
    final picked = await _picker.pickImage(source: ImageSource.camera);
    if (picked == null) return null;
    onPicked?.call();
    return _stageImage(picked);
  }

  /// One video from the library or the camera.
  Future<StagedAttachment?> pickVideo({
    required bool fromCamera,
    VoidCallback? onPicked,
  }) async {
    final picked = await _picker.pickVideo(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxDuration: const Duration(minutes: 5),
    );
    if (picked == null) return null;
    onPicked?.call();
    return stageFile(File(picked.path), name: picked.name);
  }

  /// Documents (and audio files) from Files / storage.
  Future<List<StagedAttachment>> pickDocuments({
    int limit = maxFilesPerMessage,
    VoidCallback? onPicked,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: documentExtensions,
    );
    final files = result?.files.where((f) => f.path != null).toList() ?? [];
    if (files.isEmpty) return const [];
    onPicked?.call();
    if (files.length > limit) {
      throw ChatMediaException('You can send up to $limit files at a time.');
    }
    return Future.wait(
      files.map((f) => stageFile(File(f.path!), name: f.name)),
    );
  }

  // ── Staging ───────────────────────────────────────────────────────────────

  Future<StagedAttachment> _stageImage(XFile picked) async {
    final source = File(picked.path);
    final header = await _header(source);
    final mime = _normalise(lookupMimeType(picked.path, headerBytes: header));

    // GIFs keep their animation.
    if (mime == 'image/gif') return stageFile(source, name: picked.name);

    // Small PNGs (screenshots, stickers) stay PNG: no location data to strip,
    // and re-encoding as JPEG would lose transparency and sharp text.
    if (mime == 'image/png') {
      final dims = ChatPhotoCompressor.pngSize(Uint8List.fromList(header));
      if (dims != null &&
          math.max(dims.$1, dims.$2) <= ChatPhotoCompressor.maxSide &&
          await source.length() <= ChatPhotoCompressor.targetBytes) {
        return stageFile(source, name: picked.name);
      }
    }

    // Everything else: ≤1600 px JPEG of ~300–500 KB, upright, no metadata.
    var result = await ChatPhotoCompressor.compress(picked.path);
    if (result == null) {
      // Formats/paths the direct route can't read (iCloud stubs, odd HEIC
      // variants): the general preparer makes a JPEG first.
      final jpeg = await ImageUploadPreparer.fromXFile(picked);
      result = await ChatPhotoCompressor.compress(jpeg.path);
      if (result == null) {
        return stageFile(jpeg, name: _withExtension(picked.name, 'jpg'));
      }
    }
    final temp = File(
      '${(await getTemporaryDirectory()).path}/'
      'chat_photo_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await temp.writeAsBytes(result.bytes, flush: true);
    try {
      return await stageFile(temp, name: _withExtension(picked.name, 'jpg'));
    } finally {
      unawaited(temp.delete().then((_) {}, onError: (_) {}));
    }
  }

  /// Validates [source] and copies it into the outbox folder.
  Future<StagedAttachment> stageFile(
    File source, {
    String? name,
    int? durationMs,
  }) async {
    if (!await source.exists()) {
      throw const ChatMediaException(
        "Couldn't read that file. If it's in iCloud, wait for it to download.",
      );
    }
    final size = await source.length();
    if (size == 0) {
      throw const ChatMediaException("That file is empty.");
    }
    final displayName = _cleanName(name ?? source.uri.pathSegments.last);
    final header = await _header(source);
    final mime = _normalise(
      lookupMimeType(displayName, headerBytes: header) ??
          lookupMimeType(source.path, headerBytes: header),
    );
    final kind = _allowedMime[mime];
    if (kind == null) {
      final ext = _extensionOf(displayName).toUpperCase();
      throw ChatMediaException(
        '${ext.isEmpty ? 'This' : '.$ext'} files can’t be sent in chat. '
        'Try a photo, video, PDF, Word, Excel, text or ZIP file.',
      );
    }
    final limit = kind == AttachmentKind.video
        ? maxSourceVideoBytes
        : maxFileBytes;
    if (size > limit) {
      throw ChatMediaException(
        kind == AttachmentKind.video
            ? 'That video is too long to send. Try a shorter one.'
            : '${name ?? 'That file'} is ${formatBytes(size)}. '
                  'Files can be up to ${formatBytes(maxFileBytes)}.',
      );
    }

    final dir = await _outboxDir();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final target = File('${dir.path}/${stamp}_$displayName');
    final staged = await source.copy(target.path);
    return StagedAttachment(
      file: staged,
      name: displayName,
      mimeType: mime!,
      kind: kind,
      size: size,
      durationMs: durationMs,
    );
  }

  /// A recorded voice note. The name carries the duration
  /// (`voice-12345ms-….wav`) because the server keeps `originalName` but has
  /// no duration field; the receiver reads it back for the bubble.
  Future<StagedAttachment> stageVoiceNote(File recording, int durationMs) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final ext = recording.path.toLowerCase().endsWith('.m4a') ? 'm4a' : 'wav';
    return stageFile(
      recording,
      name: 'voice-${durationMs}ms-$stamp.$ext',
      durationMs: durationMs,
    );
  }

  /// The parts of a multipart send, read from staged local files.
  static Future<List<UploadPart>> uploadPartsFor(
    List<ChatAttachment> attachments,
  ) async {
    final parts = <UploadPart>[];
    for (final a in attachments) {
      final path = ChatLocalPaths.resolve(a.localPath);
      if (path == null) {
        throw const ChatMediaException(
          'The file for this message is no longer on your phone. '
          'Delete it and send it again.',
        );
      }
      final file = File(path);
      parts.add(
        UploadPart(
          field: 'attachments',
          file: file,
          length: await file.length(),
          filename: a.displayName,
          mimeType: a.mimeType ?? 'application/octet-stream',
        ),
      );
    }
    return parts;
  }

  /// After a successful send: move staged files out of the persistent outbox
  /// into the OS-managed cache, so my own media still shows instantly without
  /// the app's storage growing forever.
  static Future<List<ChatAttachment>> retireStaged(
    List<ChatAttachment> local,
    List<ChatAttachment> server,
  ) async {
    final cacheDir = await _mediaCacheDir();
    final out = <ChatAttachment>[];
    for (var i = 0; i < server.length; i++) {
      final s = server[i];
      final path = i < local.length
          ? ChatLocalPaths.resolve(local[i].localPath)
          : null;
      String? kept;
      if (path != null) {
        try {
          final f = File(path);
          if (await f.exists()) {
            final moved = await f.rename(
              '${cacheDir.path}/${f.uri.pathSegments.last}',
            );
            kept = moved.path;
          }
        } catch (_) {
          // Cross-volume rename can fail; the network copy is the fallback.
        }
      }
      out.add(
        s.copyWith(
          localPath: kept,
          durationMs: i < local.length ? local[i].durationMs : null,
        ),
      );
    }
    return out;
  }

  /// Deletes the staged files of a send the user discarded.
  static Future<void> discardStaged(List<ChatAttachment> attachments) async {
    for (final a in attachments) {
      final path = ChatLocalPaths.resolve(a.localPath);
      if (path == null) continue;
      try {
        final f = File(path);
        if (await f.exists() && f.path.contains('/chat_outbox/')) {
          await f.delete();
        }
      } catch (_) {}
    }
  }

  // ── Downloads (documents, audio, video) ───────────────────────────────────

  static final Map<String, Future<File>> _downloads = {};

  /// Local copy of [attachment], downloading it once. Concurrent callers share
  /// one download. [onProgress] reports 0..1 when the size is known.
  static Future<File> localFileFor(
    ChatAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    final local = ChatLocalPaths.resolve(attachment.localPath);
    if (local != null) return File(local);
    final url = attachment.url;
    if (url.isEmpty) {
      throw const ChatMediaException('This file is not available.');
    }
    final cached = await cachedFileFor(attachment);
    if (cached != null) return cached;
    return _downloads[url] ??= _download(
      attachment,
      onProgress,
    ).whenComplete(() => _downloads.remove(url));
  }

  /// The already-downloaded copy, or null.
  static Future<File?> cachedFileFor(ChatAttachment attachment) async {
    final local = ChatLocalPaths.resolve(attachment.localPath);
    if (local != null) return File(local);
    if (attachment.url.isEmpty) return null;
    final f = await _cacheTarget(attachment);
    return await f.exists() ? f : null;
  }

  static Future<File> _download(
    ChatAttachment attachment,
    void Function(double progress)? onProgress,
  ) async {
    final target = await _cacheTarget(attachment);
    final partial = File('${target.path}.part');
    final client = http.Client();
    try {
      final res = await client
          .send(http.Request('GET', Uri.parse(attachment.url)))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw const ChatMediaException("Couldn't download this file.");
      }
      final total = res.contentLength ?? attachment.size ?? 0;
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call((received / total).clamp(0, 1));
        }
      } finally {
        await sink.close();
      }
      return await partial.rename(target.path);
    } on ChatMediaException {
      rethrow;
    } on TimeoutException {
      throw const ChatMediaException('The download timed out. Try again.');
    } on SocketException {
      throw const ChatMediaException('No internet connection.');
    } finally {
      client.close();
    }
  }

  static Future<File> _cacheTarget(ChatAttachment attachment) async {
    final dir = await _filesCacheDir();
    final hash = sha1
        .convert(attachment.url.codeUnits)
        .toString()
        .substring(0, 16);
    return File('${dir.path}/${hash}_${_cleanName(attachment.displayName)}');
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static Future<Directory> _outboxDir() =>
      _dir(getApplicationSupportDirectory(), 'chat_outbox');
  static Future<Directory> _mediaCacheDir() =>
      _dir(getTemporaryDirectory(), 'chat_media');
  static Future<Directory> _filesCacheDir() =>
      _dir(getTemporaryDirectory(), 'chat_files');

  static Future<Directory> _dir(Future<Directory> base, String name) async {
    final dir = Directory('${(await base).path}/$name');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<List<int>> _header(File f) async {
    try {
      final raf = await f.open();
      try {
        return await raf.read(32);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return const [];
    }
  }

  static String? _normalise(String? mime) =>
      mime == null ? null : (_mimeAliases[mime] ?? mime);

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot == -1 ? '' : name.substring(dot + 1);
  }

  static String _withExtension(String name, String ext) {
    final dot = name.lastIndexOf('.');
    return '${dot == -1 ? name : name.substring(0, dot)}.$ext';
  }

  /// Keeps names readable but safe as a path segment and a multipart filename.
  static String _cleanName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_')
        .trim();
    if (cleaned.isEmpty) return 'file';
    return cleaned.length > 120
        ? cleaned.substring(cleaned.length - 120)
        : cleaned;
  }

  /// "1.4 MB", "820 KB".
  static String formatBytes(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    const kb = 1024;
    const mb = kb * 1024;
    if (bytes >= mb) {
      final v = bytes / mb;
      return '${v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} MB';
    }
    if (bytes >= kb) return '${(bytes / kb).round()} KB';
    return '$bytes B';
  }

  /// Voice-note length: recorded on this device, or read from the
  /// `voice-<ms>ms-` name the sender's app gives it.
  static Duration? voiceDuration(ChatAttachment a) {
    if (a.durationMs != null) return Duration(milliseconds: a.durationMs!);
    final match = RegExp(r'^voice-(\d+)ms-').firstMatch(a.displayName);
    final ms = match == null ? null : int.tryParse(match.group(1)!);
    return ms == null ? null : Duration(milliseconds: ms);
  }

  static bool isVoiceNote(ChatAttachment a) =>
      a.isAudio && a.displayName.startsWith('voice-');
}

/// Finds a chat file saved on this phone after iOS has moved the app's data
/// folder.
///
/// iOS gives the app a new container path on every update or reinstall, so a
/// saved absolute path (`…/Application/<old-id>/Library/Caches/chat_media/x`)
/// stops matching even though the file is still there. This re-roots the
/// path under the current folders by its `chat_*` segment.
class ChatLocalPaths {
  ChatLocalPaths._();

  static String? _temp;
  static String? _support;

  /// Call once at startup, before chats render.
  static Future<void> init() async {
    try {
      final dirs = await Future.wait([
        getTemporaryDirectory(),
        getApplicationSupportDirectory(),
      ]);
      _temp = dirs[0].path;
      _support = dirs[1].path;
    } catch (_) {
      // Paths stay unresolved; callers fall back to the network copy.
    }
  }

  @visibleForTesting
  static void setRootsForTest({required String temp, required String support}) {
    _temp = temp;
    _support = support;
  }

  static const _markers = {
    '/chat_outbox/': true, // application support
    '/chat_media/': false, // temporary (caches)
    '/chat_files/': false,
    '/chat_thumbs/': false,
  };

  /// [path] if the file is there, else the same file under today's folders,
  /// else `null`.
  static String? resolve(String? path) {
    if (path == null || path.isEmpty) return null;
    if (File(path).existsSync()) return path;
    for (final entry in _markers.entries) {
      final i = path.indexOf(entry.key);
      if (i == -1) continue;
      final base = entry.value ? _support : _temp;
      if (base == null) return null;
      final moved = '$base${path.substring(i)}';
      return File(moved).existsSync() ? moved : null;
    }
    return null;
  }
}
