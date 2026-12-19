import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_audio_service.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/chat/presentation/widgets/attachments/chat_attachment_views.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

/// Opens the system share sheet for a chat file ("Save Image", "Save to
/// Files", other apps).
Future<void> shareChatFile(File file, String name) =>
    shareChatFiles([(file, name)]);

/// Shares several chat files in one sheet.
Future<void> shareChatFiles(List<(File, String)> files) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [for (final (f, n) in files) XFile(f.path, name: n)],
      fileNameOverrides: [for (final (_, n) in files) n],
    ),
  );
}

/// Full-screen photos and videos of one message: swipe between them, pinch
/// to zoom photos, play videos, share.
class ChatMediaViewer extends StatefulWidget {
  const ChatMediaViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.title,
    this.subtitle,
  });

  final List<ChatAttachment> items;
  final int initialIndex;
  final String title;

  /// ISO send time.
  final String? subtitle;

  static Future<void> open(
    BuildContext context, {
    required List<ChatAttachment> items,
    required int initialIndex,
    required String title,
    String? subtitle,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    ChatAudioPlayback.instance.stop();
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => ChatMediaViewer(
          items: items,
          initialIndex: initialIndex,
          title: title,
          subtitle: subtitle,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<ChatMediaViewer> createState() => _ChatMediaViewerState();
}

class _ChatMediaViewerState extends State<ChatMediaViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late final RxInt _index = widget.initialIndex.obs;
  final RxBool _chrome = true.obs;
  final RxBool _sharing = false.obs;

  @override
  void dispose() {
    _pages.dispose();
    _index.close();
    _chrome.close();
    _sharing.close();
    super.dispose();
  }

  Future<void> _share() async {
    if (_sharing.value) return;
    _sharing.value = true;
    try {
      final a = widget.items[_index.value];
      final file = await ChatMediaService.localFileFor(a);
      await shareChatFile(file, a.displayName);
    } catch (e) {
      SnackbarService.error(e.toString());
    } finally {
      if (mounted) _sharing.value = false;
    }
  }

  String? get _time {
    final dt = DateTime.tryParse(widget.subtitle ?? '')?.toLocal();
    return dt == null ? null : DateFormat('d MMM, h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.length;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              itemCount: count,
              onPageChanged: (i) => _index.value = i,
              itemBuilder: (context, i) {
                final a = widget.items[i];
                return a.isVideo
                    ? Obx(
                        () => _VideoPage(
                          attachment: a,
                          active: i == _index.value,
                        ),
                      )
                    : _PhotoPage(attachment: a, onTap: () => _chrome.toggle());
              },
            ),
            Obx(
              () => AnimatedOpacity(
                opacity: _chrome.value ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_chrome.value,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black54, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Close',
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.textMd(
                                      color: Colors.white,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    [
                                      ?_time,
                                      if (count > 1)
                                        '${_index.value + 1} of $count',
                                    ].join(' · '),
                                    style: AppTextStyle.textXs(
                                      color: Colors.white70,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Share or save',
                              onPressed: _share,
                              icon: _sharing.value
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      Platform.isIOS
                                          ? Icons.ios_share_rounded
                                          : Icons.share_rounded,
                                      color: Colors.white,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({required this.attachment, required this.onTap});
  final ChatAttachment attachment;
  final VoidCallback onTap;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  final TransformationController _zoom = TransformationController();
  TapDownDetails? _doubleTap;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final p = _doubleTap?.localPosition ?? Offset.zero;
    const scale = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (scale - 1), -p.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _doubleTap = d,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: Hero(
            tag: chatMediaHeroTag(widget.attachment),
            child: Image(
              image: chatImageProvider(widget.attachment),
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
              errorBuilder: (context, _, _) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 48,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoPage extends StatefulWidget {
  const _VideoPage({required this.attachment, required this.active});
  final ChatAttachment attachment;
  final bool active;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  final Rxn<VideoPlayerController> _video = Rxn<VideoPlayerController>();
  final RxnString _error = RxnString();
  final RxBool _controls = true.obs;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cached = await ChatMediaService.cachedFileFor(widget.attachment);
      final c = cached != null
          ? VideoPlayerController.file(cached)
          : VideoPlayerController.networkUrl(Uri.parse(widget.attachment.url));
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      _video.value = c;
      if (widget.active) _play();
    } catch (_) {
      if (mounted) _error.value = "This video can't be played.";
    }
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (!widget.active && old.active) _video.value?.pause();
  }

  void _play() {
    _video.value?.play();
    _scheduleHide();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_video.value?.value.isPlaying ?? false)) {
        _controls.value = false;
      }
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _video.value?.dispose();
    _video.close();
    _error.close();
    _controls.close();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final error = _error.value;
    if (error != null) {
      return Center(
        child: Text(error, style: AppTextStyle.textSm(color: Colors.white70)),
      );
    }
    final c = _video.value;
    if (c == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final controls = _controls.value;
    // The controller is itself a listenable: only this subtree follows the
    // playback position, not the whole page.
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: c,
      builder: (context, v, _) => _player(c, v, controls),
    );
  });

  Widget _player(VideoPlayerController c, VideoPlayerValue v, bool controls) {
    final ended = v.duration > Duration.zero && v.position >= v.duration;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _controls.toggle();
        if (_controls.value) _scheduleHide();
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(c)),
          if (v.isBuffering)
            const CircularProgressIndicator(color: Colors.white),
          AnimatedOpacity(
            opacity: controls || !v.isPlaying ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: IgnorePointer(
              ignoring: !(controls || !v.isPlaying),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    iconSize: 64,
                    tooltip: v.isPlaying ? 'Pause' : 'Play',
                    icon: Icon(
                      v.isPlaying
                          ? Icons.pause_circle_filled_rounded
                          : (ended
                                ? Icons.replay_circle_filled_rounded
                                : Icons.play_circle_fill_rounded),
                      color: Colors.white,
                    ),
                    onPressed: () {
                      if (v.isPlaying) {
                        c.pause();
                      } else {
                        if (ended) c.seekTo(Duration.zero);
                        _play();
                      }
                    },
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 0,
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Text(
                              _fmt(v.position),
                              style: AppTextStyle.textXs(color: Colors.white),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: VideoProgressIndicator(
                                c,
                                allowScrubbing: true,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                colors: const VideoProgressColors(
                                  playedColor: Colors.white,
                                  bufferedColor: Colors.white38,
                                  backgroundColor: Colors.white24,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _fmt(v.duration),
                              style: AppTextStyle.textXs(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
