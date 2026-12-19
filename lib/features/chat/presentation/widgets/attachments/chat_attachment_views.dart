import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_attachment_uploader.dart';
import 'package:loci/features/chat/domain/services/chat_audio_service.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/chat/domain/services/chat_video_service.dart';
import 'package:loci/features/chat/presentation/widgets/attachments/chat_media_viewer.dart';
import 'package:open_filex/open_filex.dart';

/// Image to show for an attachment: the on-device copy when it still exists
/// (instant, no flash after my own send), otherwise the network copy.
ImageProvider chatImageProvider(ChatAttachment a, {int? cacheWidth}) {
  final path = ChatLocalPaths.resolve(a.localPath);
  if (path != null) {
    final file = FileImage(File(path));
    return cacheWidth == null ? file : ResizeImage(file, width: cacheWidth);
  }
  return CachedNetworkImageProvider(a.url, maxWidth: cacheWidth);
}

/// All attachments of one message, laid out the way messengers do: photos
/// and videos as a grid, then voice notes / audio, then files.
class ChatAttachmentsView extends StatelessWidget {
  const ChatAttachmentsView({
    super.key,
    required this.message,
    required this.isMe,
    required this.foreground,
    required this.maxWidth,
    required this.upload,
    required this.onCancelUpload,
    required this.senderName,
  });

  final ChatMessageModel message;
  final bool isMe;

  /// Text/icon color on this bubble.
  final Color foreground;
  final double maxWidth;

  /// Where the send is while the message is uploading, else null.
  final UploadStatus? upload;
  final VoidCallback onCancelUpload;
  final String senderName;

  @override
  Widget build(BuildContext context) {
    final visual = message.attachments
        .where((a) => a.isImage || a.isVideo)
        .toList();
    final audio = message.attachments.where((a) => a.isAudio).toList();
    final docs = message.attachments.where((a) => a.isDocument).toList();
    final uploading = message.status == 'sending';

    final children = <Widget>[];
    if (visual.isNotEmpty) {
      children.add(
        _MediaGrid(
          items: visual,
          width: maxWidth,
          uploading: uploading,
          progress: upload?.ringValue,
          label: upload?.label,
          onCancel: onCancelUpload,
          onOpen: (index) => ChatMediaViewer.open(
            context,
            items: visual,
            initialIndex: index,
            title: isMe ? 'You' : senderName,
            subtitle: message.createdAt,
          ),
        ),
      );
    }
    for (var i = 0; i < audio.length; i++) {
      children.add(
        ChatAudioTile(
          playbackKey: '${message.id}#a$i',
          attachment: audio[i],
          foreground: foreground,
          isMe: isMe,
          uploading: uploading,
          progress: upload?.ringValue,
          onCancel: onCancelUpload,
        ),
      );
    }
    for (final d in docs) {
      children.add(
        ChatDocumentTile(
          attachment: d,
          foreground: foreground,
          isMe: isMe,
          uploading: uploading,
          progress: upload?.ringValue,
          onCancel: onCancelUpload,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          children[i],
        ],
      ],
    );
  }
}

// ── Photos & videos ─────────────────────────────────────────────────────────

class _MediaGrid extends StatelessWidget {
  const _MediaGrid({
    required this.items,
    required this.width,
    required this.uploading,
    required this.progress,
    this.label,
    required this.onCancel,
    required this.onOpen,
  });

  final List<ChatAttachment> items;
  final double width;
  final bool uploading;
  final double? progress;

  /// "Compressing 40%", "2.1 / 5.4 MB", "Finishing…".
  final String? label;
  final VoidCallback onCancel;
  final ValueChanged<int> onOpen;

  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget tile(int i, double w, double h, {int extra = 0}) => _MediaTile(
      attachment: items[i],
      width: w,
      height: h,
      cacheWidth: (w * dpr).round(),
      extraCount: extra,
      onTap: uploading ? null : () => onOpen(i),
    );

    final n = items.length;
    final Widget grid;
    if (n == 1) {
      grid = tile(0, width, width * 1.15);
    } else if (n == 2) {
      final w = (width - _gap) / 2;
      grid = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tile(0, w, w * 1.3),
          const SizedBox(width: _gap),
          tile(1, w, w * 1.3),
        ],
      );
    } else if (n == 3) {
      final w = (width - _gap) / 2;
      final h = w * 2 + _gap;
      grid = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tile(0, w, h),
          const SizedBox(width: _gap),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              tile(1, w, w),
              const SizedBox(height: _gap),
              tile(2, w, w),
            ],
          ),
        ],
      );
    } else {
      final w = (width - _gap) / 2;
      grid = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              tile(0, w, w),
              const SizedBox(width: _gap),
              tile(1, w, w),
            ],
          ),
          const SizedBox(height: _gap),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              tile(2, w, w),
              const SizedBox(width: _gap),
              tile(3, w, w, extra: n - 4),
            ],
          ),
        ],
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(17),
      child: Stack(
        alignment: Alignment.center,
        children: [
          grid,
          if (uploading)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    UploadProgressRing(
                      progress: progress,
                      color: Colors.white,
                      onCancel: onCancel,
                      size: 52,
                    ),
                    if (label != null) ...[
                      const SizedBox(height: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            label!,
                            style:
                                AppTextStyle.textXs(
                                  color: Colors.white,
                                  weight: FontWeight.w600,
                                ).copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.attachment,
    required this.width,
    required this.height,
    required this.cacheWidth,
    required this.extraCount,
    required this.onTap,
  });

  final ChatAttachment attachment;
  final double width;
  final double height;
  final int cacheWidth;
  final int extraCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final Widget content;
    if (attachment.isVideo) {
      content = _VideoPlaceholder(attachment: attachment);
    } else {
      content = Image(
        image: chatImageProvider(attachment, cacheWidth: cacheWidth),
        fit: BoxFit.cover,
        width: width,
        height: height,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, sync) => sync
            ? child
            : AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: child,
              ),
        errorBuilder: (context, _, _) => ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Icon(
            Icons.broken_image_outlined,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Semantics(
      button: onTap != null,
      label: attachment.isVideo ? 'Video' : 'Photo',
      child: GestureDetector(
        onTap: onTap,
        child: Hero(
          tag: _heroTag(attachment),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: scheme.surfaceContainerHighest),
                content,
                if (extraCount > 0)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: Text(
                        '+$extraCount',
                        style: AppTextStyle.textXl(
                          color: Colors.white,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _heroTag(ChatAttachment a) =>
    'chat-media-${a.url.isNotEmpty ? a.url : a.localPath}';

/// Shared with the viewer so the Hero flight lines up.
String chatMediaHeroTag(ChatAttachment a) => _heroTag(a);

/// A video tile: its poster frame (made on the phone, cached) under a play
/// button, falling back to a dark gradient until/unless one is available.
class _VideoPlaceholder extends StatefulWidget {
  const _VideoPlaceholder({required this.attachment});
  final ChatAttachment attachment;

  @override
  State<_VideoPlaceholder> createState() => _VideoPlaceholderState();
}

class _VideoPlaceholderState extends State<_VideoPlaceholder> {
  final Rxn<File> _poster = Rxn<File>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poster.close();
    super.dispose();
  }

  @override
  void didUpdateWidget(_VideoPlaceholder old) {
    super.didUpdateWidget(old);
    final a = widget.attachment;
    if (a.url != old.attachment.url ||
        a.localPath != old.attachment.localPath) {
      _load();
    }
  }

  void _load() {
    final a = widget.attachment;
    final cached = ChatVideoThumbnails.cached(a);
    _poster.value = cached;
    if (cached != null) return;
    ChatVideoThumbnails.forAttachment(a).then((file) {
      if (!mounted || file == null) return;
      if (widget.attachment.url != a.url ||
          widget.attachment.localPath != a.localPath) {
        return;
      }
      _poster.value = file;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = ChatMediaService.formatBytes(widget.attachment.size);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1F2A30), Color(0xFF0D1417)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Obx(() {
            final poster = _poster.value;
            if (poster == null) return const SizedBox.shrink();
            return Image.file(
              poster,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: (context, child, frame, sync) => sync
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: child,
                    ),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
          }),
          Center(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white70, width: 1.5),
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 32,
              ),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                    if (size.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Text(
                        size,
                        style: AppTextStyle.textXs(color: Colors.white),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Upload ring ─────────────────────────────────────────────────────────────

/// Circular upload progress with a cancel (×) in the middle.
class UploadProgressRing extends StatelessWidget {
  const UploadProgressRing({
    super.key,
    required this.progress,
    required this.color,
    required this.onCancel,
    this.size = 40,
  });

  final double? progress;
  final Color color;
  final VoidCallback onCancel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Semantics(
      button: true,
      label: p == null
          ? 'Preparing upload. Cancel'
          : 'Uploading ${(p * 100).round()} percent. Cancel',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onCancel();
        },
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  shape: BoxShape.circle,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: p ?? 0),
                  duration: const Duration(milliseconds: 200),
                  builder: (context, value, _) => CircularProgressIndicator(
                    // Spins before the first bytes go out, and again once all
                    // are sent while the server stores the file.
                    value: (p == null || p == 0 || p >= 1)
                        ? null
                        : value.clamp(0.02, 1),
                    strokeWidth: 2.5,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.25),
                  ),
                ),
              ),
              Icon(Icons.close_rounded, color: color, size: size * 0.45),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Voice notes & audio ─────────────────────────────────────────────────────

class ChatAudioTile extends StatelessWidget {
  const ChatAudioTile({
    super.key,
    required this.playbackKey,
    required this.attachment,
    required this.foreground,
    required this.isMe,
    required this.uploading,
    required this.progress,
    required this.onCancel,
  });

  final String playbackKey;
  final ChatAttachment attachment;
  final Color foreground;
  final bool isMe;
  final bool uploading;
  final double? progress;
  final VoidCallback onCancel;

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final voice = ChatMediaService.isVoiceNote(attachment);
    final known = ChatMediaService.voiceDuration(attachment);
    final playback = ChatAudioPlayback.instance;

    return ValueListenableBuilder<AudioPlaybackState>(
      valueListenable: playback.state,
      builder: (context, state, _) {
        final active = state.key == playbackKey;
        final playing = active && state.playing;
        final loading = active && state.loading && !state.playing;
        final duration = (active ? state.duration : null) ?? known;
        final position = active ? state.position : Duration.zero;
        final fraction = (duration == null || duration.inMilliseconds == 0)
            ? 0.0
            : (position.inMilliseconds / duration.inMilliseconds).clamp(
                0.0,
                1.0,
              );

        final Widget button;
        if (uploading) {
          button = UploadProgressRing(
            progress: progress,
            color: foreground,
            onCancel: onCancel,
            size: 40,
          );
        } else {
          button = Semantics(
            button: true,
            label: playing ? 'Pause voice message' : 'Play voice message',
            child: GestureDetector(
              onTap: () => playback.toggle(playbackKey, attachment),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: foreground.withValues(alpha: isMe ? 0.22 : 0.1),
                ),
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(11),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: foreground,
                        ),
                      )
                    : Icon(
                        active && state.error
                            ? Icons.error_outline_rounded
                            : playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: foreground,
                        size: 26,
                      ),
              ),
            ),
          );
        }

        final timeText = active && (playing || position > Duration.zero)
            ? _fmt(position)
            : (duration == null ? '' : _fmt(duration));

        return SizedBox(
          width: 230,
          child: Row(
            children: [
              button,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!voice) ...[
                      Text(
                        attachment.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.textXs(
                          color: foreground,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    LayoutBuilder(
                      builder: (context, c) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) {
                          if (!active || duration == null) return;
                          final f = (d.localPosition.dx / c.maxWidth).clamp(
                            0.0,
                            1.0,
                          );
                          playback.seek(playbackKey, duration * f);
                        },
                        child: _Waveform(
                          seed:
                              attachment.displayName.hashCode ^
                              attachment.size.hashCode,
                          fraction: fraction,
                          color: foreground,
                          width: c.maxWidth,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      timeText,
                      style:
                          AppTextStyle.textXs(
                            color: foreground.withValues(alpha: 0.75),
                          ).copyWith(
                            fontSize: 11,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bars of a voice note, filled up to [fraction]. The shape is derived from
/// the file so every note looks distinct and stable across rebuilds.
class _Waveform extends StatelessWidget {
  const _Waveform({
    required this.seed,
    required this.fraction,
    required this.color,
    required this.width,
  });

  final int seed;
  final double fraction;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, 26),
      painter: _WaveformPainter(seed, fraction, color),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.seed, this.fraction, this.color);
  final int seed;
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 3.0;
    const gap = 2.0;
    final count = (size.width / (barWidth + gap)).floor();
    final rng = math.Random(seed);
    final played = Paint()..color = color;
    final unplayed = Paint()..color = color.withValues(alpha: 0.35);
    for (var i = 0; i < count; i++) {
      // Smooth-ish envelope: louder in the middle, random texture on top.
      final envelope = math.sin(math.pi * (i + 0.5) / count) * 0.5 + 0.5;
      final h = (0.25 + rng.nextDouble() * 0.75 * envelope) * size.height;
      final x = i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, (size.height - h) / 2, barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, (i + 0.5) / count <= fraction ? played : unplayed);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.fraction != fraction || old.color != color || old.seed != seed;
}

// ── Files ───────────────────────────────────────────────────────────────────

class ChatDocumentTile extends StatefulWidget {
  const ChatDocumentTile({
    super.key,
    required this.attachment,
    required this.foreground,
    required this.isMe,
    required this.uploading,
    required this.progress,
    required this.onCancel,
  });

  final ChatAttachment attachment;
  final Color foreground;
  final bool isMe;
  final bool uploading;
  final double? progress;
  final VoidCallback onCancel;

  @override
  State<ChatDocumentTile> createState() => _ChatDocumentTileState();
}

class _ChatDocumentTileState extends State<ChatDocumentTile> {
  final RxBool _downloaded = false.obs;
  final Rxn<double> _downloadProgress = Rxn<double>(); // set while downloading

  @override
  void initState() {
    super.initState();
    _checkCached();
  }

  @override
  void dispose() {
    _downloaded.close();
    _downloadProgress.close();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatDocumentTile old) {
    super.didUpdateWidget(old);
    if (old.attachment.url != widget.attachment.url) _checkCached();
  }

  Future<void> _checkCached() async {
    final f = await ChatMediaService.cachedFileFor(widget.attachment);
    if (mounted) _downloaded.value = f != null;
  }

  Future<void> _open() async {
    if (widget.uploading || _downloadProgress.value != null) return;
    _downloadProgress.value = _downloaded.value ? null : 0;
    try {
      final file = await ChatMediaService.localFileFor(
        widget.attachment,
        onProgress: (p) {
          if (mounted) _downloadProgress.value = p;
        },
      );
      if (!mounted) return;
      _downloaded.value = true;
      _downloadProgress.value = null;
      final result = await OpenFilex.open(
        file.path,
        type: widget.attachment.mimeType,
      );
      if (result.type != ResultType.done) {
        // No app can open it: offer the share sheet (Save to Files, etc.).
        await shareChatFile(file, widget.attachment.displayName);
      }
    } catch (e) {
      if (mounted) _downloadProgress.value = null;
      SnackbarService.error(e.toString());
    }
  }

  ({IconData icon, Color color, String label}) _style() {
    final ext = widget.attachment.extension;
    return switch (ext) {
      'pdf' => (
        icon: Icons.picture_as_pdf_rounded,
        color: const Color(0xFFE5484D),
        label: 'PDF',
      ),
      'doc' || 'docx' => (
        icon: Icons.description_rounded,
        color: const Color(0xFF2F6FEB),
        label: 'Word',
      ),
      'xls' || 'xlsx' => (
        icon: Icons.grid_on_rounded,
        color: const Color(0xFF1F9D55),
        label: 'Excel',
      ),
      'zip' => (
        icon: Icons.folder_zip_rounded,
        color: const Color(0xFFD97706),
        label: 'ZIP',
      ),
      'txt' => (
        icon: Icons.notes_rounded,
        color: const Color(0xFF64748B),
        label: 'Text',
      ),
      _ => (
        icon: Icons.insert_drive_file_rounded,
        color: const Color(0xFF64748B),
        label: ext.toUpperCase(),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final style = _style();
    final fg = widget.foreground;
    final size = ChatMediaService.formatBytes(widget.attachment.size);
    final meta = [style.label, size].where((s) => s.isNotEmpty).join(' · ');

    final Widget trailing = widget.uploading
        ? UploadProgressRing(
            progress: widget.progress,
            color: fg,
            onCancel: widget.onCancel,
            size: 34,
          )
        : Obx(() {
            final downloading = _downloadProgress.value;
            if (downloading != null) {
              return SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(
                  value: downloading == 0 ? null : downloading,
                  strokeWidth: 2.5,
                  color: fg,
                ),
              );
            }
            return _downloaded.value
                ? Icon(
                    Icons.open_in_new_rounded,
                    color: fg.withValues(alpha: 0.8),
                    size: 20,
                  )
                : Icon(
                    Icons.download_rounded,
                    color: fg.withValues(alpha: 0.8),
                    size: 22,
                  );
          });

    return Semantics(
      button: true,
      label: 'File ${widget.attachment.displayName}, $meta. Open',
      child: GestureDetector(
        onTap: _open,
        child: Container(
          width: 240,
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: widget.isMe ? 0.14 : 0.06),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 44,
                decoration: BoxDecoration(
                  color: style.color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(style.icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.attachment.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.textSm(
                        color: fg,
                        weight: FontWeight.w600,
                      ).copyWith(height: 1.25),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        style: AppTextStyle.textXs(
                          color: fg.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
