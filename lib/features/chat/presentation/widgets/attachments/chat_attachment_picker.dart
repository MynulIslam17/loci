import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/app_colors.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/image_upload_preparer.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';

/// What the user chose to send: staged files plus an optional caption.
class AttachmentSelection {
  const AttachmentSelection(this.items, this.caption);
  final List<StagedAttachment> items;
  final String? caption;
}

enum _Source { camera, media, video, document }

/// The 📎 flow: choose a source, pick, then review with a caption.
/// Returns null when the user backs out at any step.
Future<AttachmentSelection?> pickChatAttachments(
  BuildContext context, {
  required ChatMediaService media,
  String initialCaption = '',
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final source = await showModalBottomSheet<_Source>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => const _SourceSheet(),
  );
  if (source == null || !context.mounted) return null;

  // Shown from the moment the system picker closes until the preview opens,
  // while photos are compressed and files copied.
  final preparing = _PreparingOverlay(context);
  List<StagedAttachment> picked;
  try {
    picked = switch (source) {
      _Source.camera => [?await media.takePhoto(onPicked: preparing.show)],
      _Source.media => await media.pickMedia(onPicked: preparing.show),
      _Source.video => [
        ?await media.pickVideo(fromCamera: true, onPicked: preparing.show),
      ],
      _Source.document => await media.pickDocuments(onPicked: preparing.show),
    };
  } on ChatMediaException catch (e) {
    SnackbarService.error(e.message);
    return null;
  } on ImagePickException catch (e) {
    SnackbarService.error(e.toString());
    return null;
  } on PlatformException catch (e) {
    final denied = e.code.contains('denied') || e.code.contains('access');
    SnackbarService.error(
      denied
          ? 'Allow access in Settings to send ${source == _Source.document ? 'files' : 'photos and videos'}.'
          : "Couldn't open the picker. Please try again.",
    );
    return null;
  } finally {
    preparing.hide();
  }
  if (picked.isEmpty || !context.mounted) return null;

  return showModalBottomSheet<AttachmentSelection>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        _PreviewSheet(items: picked, initialCaption: initialCaption),
  ).then((selection) {
    if (selection == null) {
      ChatMediaService.discardStaged(
        picked.map((s) => s.toLocalAttachment()).toList(),
      );
    }
    return selection;
  });
}

/// A small "Preparing…" card over the chat. An overlay entry rather than a
/// dialog, so it never interferes with the navigator or the sheets after it.
class _PreparingOverlay {
  _PreparingOverlay(this._context);
  final BuildContext _context;
  OverlayEntry? _entry;

  void show() {
    if (_entry != null || !_context.mounted) return;
    final overlay = Overlay.maybeOf(_context, rootOverlay: true);
    if (overlay == null) return;
    _entry = OverlayEntry(builder: (_) => const _PreparingCard());
    overlay.insert(_entry!);
  }

  void hide() {
    _entry?.remove();
    _entry = null;
  }
}

class _PreparingCard extends StatelessWidget {
  const _PreparingCard();

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Positioned.fill(
      child: AbsorbPointer(
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.25),
          child: Center(
            child: Semantics(
              liveRegion: true,
              label: 'Preparing',
              child: Material(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 18,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        'Preparing…',
                        style: AppTextStyle.textSm(
                          color: scheme.onSurface,
                          weight: FontWeight.w600,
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
    );
  }
}

class _SourceSheet extends StatelessWidget {
  const _SourceSheet();

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    Widget option(_Source s, IconData icon, String label, Color color) {
      return Expanded(
        child: Semantics(
          button: true,
          label: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.pop(context, s),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 26),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.textXs(
                      color: scheme.onSurface,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  option(
                    _Source.camera,
                    Icons.photo_camera_rounded,
                    'Camera',
                    AppColors.primaryG600,
                  ),
                  option(
                    _Source.media,
                    Icons.photo_library_rounded,
                    'Photos &\nvideos',
                    const Color(0xFF7C5CFF),
                  ),
                  option(
                    _Source.video,
                    Icons.videocam_rounded,
                    'Record\nvideo',
                    const Color(0xFFE5484D),
                  ),
                  option(
                    _Source.document,
                    Icons.insert_drive_file_rounded,
                    'Document',
                    const Color(0xFF2F6FEB),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Up to ${ChatMediaService.maxFilesPerMessage} files · '
                '${ChatMediaService.formatBytes(ChatMediaService.maxFileBytes)} each',
                style: AppTextStyle.textXs(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewSheet extends StatefulWidget {
  const _PreviewSheet({required this.items, required this.initialCaption});
  final List<StagedAttachment> items;
  final String initialCaption;

  @override
  State<_PreviewSheet> createState() => _PreviewSheetState();
}

class _PreviewSheetState extends State<_PreviewSheet> {
  late final RxList<StagedAttachment> _items = <StagedAttachment>[
    ...widget.items,
  ].obs;
  late final TextEditingController _caption = TextEditingController(
    text: widget.initialCaption,
  );

  @override
  void dispose() {
    _caption.dispose();
    _items.close();
    super.dispose();
  }

  void _remove(StagedAttachment s) {
    _items.remove(s);
    ChatMediaService.discardStaged([s.toLocalAttachment()]);
    if (_items.isEmpty) Navigator.pop(context);
  }

  void _send() {
    HapticFeedback.lightImpact();
    final text = _caption.text.trim();
    Navigator.pop(
      context,
      AttachmentSelection(List.of(_items), text.isEmpty ? null : text),
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() => _buildSheet(context));

  Widget _buildSheet(BuildContext context) {
    final scheme = context.colorScheme;
    final total = _items.fold<int>(0, (s, i) => s + i.size);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final single =
        _items.length == 1 && _items.first.kind == AttachmentKind.image;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _items.length == 1
                            ? 'Send 1 item'
                            : 'Send ${_items.length} items',
                        style: AppTextStyle.textMd(
                          color: scheme.onSurface,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      ChatMediaService.formatBytes(total),
                      style: AppTextStyle.textXs(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (single)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                      ),
                      child: Image.file(
                        _items.first.file,
                        fit: BoxFit.contain,
                        width: double.infinity,
                        cacheWidth: 1080,
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 112,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, i) => _PreviewTile(
                        item: _items[i],
                        onRemove: () => _remove(_items[i]),
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _caption,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 10000,
                        textCapitalization: TextCapitalization.sentences,
                        style: AppTextStyle.textSm(color: scheme.onSurface),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'Add a caption…',
                          hintStyle: AppTextStyle.textSm(
                            color: scheme.onSurfaceVariant,
                          ),
                          filled: true,
                          fillColor: scheme.surfaceContainer,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: 'Send',
                      child: GestureDetector(
                        onTap: _send,
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                AppColors.primaryG500,
                                AppColors.primaryG700,
                              ],
                            ),
                          ),
                          child: const Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 21,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewTile extends StatelessWidget {
  const _PreviewTile({required this.item, required this.onRemove});
  final StagedAttachment item;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final Widget body;
    if (item.kind == AttachmentKind.image) {
      body = Image.file(
        File(item.file.path),
        fit: BoxFit.cover,
        cacheWidth: 300,
      );
    } else {
      final icon = switch (item.kind) {
        AttachmentKind.video => Icons.videocam_rounded,
        AttachmentKind.audio => Icons.audiotrack_rounded,
        _ => Icons.insert_drive_file_rounded,
      };
      body = ColoredBox(
        color: item.kind == AttachmentKind.video
            ? const Color(0xFF1F2A30)
            : scheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 30,
                color: item.kind == AttachmentKind.video
                    ? Colors.white
                    : scheme.primary,
              ),
              const SizedBox(height: 6),
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTextStyle.textXs(
                  color: item.kind == AttachmentKind.video
                      ? Colors.white70
                      : scheme.onSurface,
                ).copyWith(fontSize: 10.5),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      width: 100,
      child: Stack(
        children: [
          Positioned.fill(
            top: 8,
            right: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: body,
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Semantics(
              button: true,
              label: 'Remove ${item.name}',
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: scheme.onSurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 2),
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: scheme.surface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
