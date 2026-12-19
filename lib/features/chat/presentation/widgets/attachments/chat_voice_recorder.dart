import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/app_colors.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/domain/services/chat_audio_service.dart';
import 'package:loci/features/chat/domain/services/chat_sound_effects.dart';

enum VoiceRecordPhase { idle, holding, locked }

/// State of the hold-to-record voice note gesture, Messenger/WhatsApp style:
/// hold the mic to record, release to send, slide left to cancel, slide up
/// to lock and keep recording hands-free.
class VoiceRecordController extends ChangeNotifier {
  VoiceRecordController({required this.onRecorded});

  /// Called with a finished recording to send.
  final void Function(File file, Duration duration) onRecorded;

  final ChatVoiceRecorder _recorder = ChatVoiceRecorder();
  VoiceRecordPhase _phase = VoiceRecordPhase.idle;
  VoiceRecordPhase get phase => _phase;
  bool get isRecording => _phase != VoiceRecordPhase.idle;

  Duration get elapsed => _recorder.elapsed;

  /// Recent input levels (0..1), newest last, for the live waveform.
  final List<double> levels = [];

  /// Finger offset from where the hold started.
  Offset drag = Offset.zero;

  static const double cancelDistance = 110;
  static const double lockDistance = 70;

  /// How long the mic must be held before recording starts. A quicker tap
  /// only shows a hint, so a stray touch never records or beeps.
  static const Duration holdDelay = Duration(milliseconds: 200);

  /// Finger travel before the gesture commits to one direction: left
  /// (cancel) or up (lock). A diagonal slide can't do both.
  static const double _axisSlop = 12;

  Timer? _ticker;
  Timer? _holdTimer;
  StreamSubscription<double>? _levelSub;
  Axis? _axis;
  bool _starting = false;
  bool _releasedWhileStarting = false;
  bool _cancelledWhileStarting = false;
  bool _disposed = false;

  /// Finger down on the mic: start once it's still down after [holdDelay].
  void press() {
    if (isRecording || _starting || _holdTimer != null) return;
    ChatSoundEffects.instance.preload();
    _holdTimer = Timer(holdDelay, () {
      _holdTimer = null;
      unawaited(_begin());
    });
  }

  Future<void> _begin() async {
    _starting = true;
    _releasedWhileStarting = false;
    _cancelledWhileStarting = false;
    try {
      final granted = await _recorder.hasPermission();
      if (_disposed) return;
      if (!granted) {
        SnackbarService.error(
          'Allow microphone access in Settings to send voice messages.',
        );
        return;
      }
      // The permission prompt took the finger away: don't record.
      if (_cancelledWhileStarting || _releasedWhileStarting) return;
      HapticFeedback.mediumImpact();
      unawaited(ChatSoundEffects.instance.play(ChatSound.voiceStart));
      _phase = VoiceRecordPhase.holding;
      drag = Offset.zero;
      _axis = null;
      levels.clear();
      notifyListeners();
      // Let the beep finish first, so it isn't in the voice note.
      await Future<void>.delayed(ChatSoundEffects.startSoundLength);
      if (_disposed || _cancelledWhileStarting) return;
      await _recorder.start();
      if (_disposed) return;
      if (_cancelledWhileStarting) {
        await _recorder.cancel();
        return;
      }
      _levelSub = _recorder.levels().listen((l) {
        levels.add(l);
        if (levels.length > 48) levels.removeAt(0);
      });
      _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (elapsed >= ChatVoiceRecorder.maxDuration) {
          unawaited(_finish(send: true));
        } else {
          notifyListeners();
        }
      });
      notifyListeners();
    } catch (e) {
      debugPrint('VoiceRecordController: $e');
      SnackbarService.error("Couldn't start recording. Please try again.");
      await _reset();
    } finally {
      _starting = false;
    }
    // The finger came up while the recorder was still starting.
    if (_releasedWhileStarting && isRecording) await release();
  }

  void move(Offset offset) {
    if (_phase != VoiceRecordPhase.holding) return;
    // Back near the mic: free to pick a direction again.
    if (offset.distance < _axisSlop) {
      _axis = null;
    } else {
      _axis ??= offset.dx.abs() >= offset.dy.abs()
          ? Axis.horizontal
          : Axis.vertical;
    }
    drag = switch (_axis) {
      Axis.horizontal => Offset(offset.dx.clamp(-200.0, 0.0), 0),
      Axis.vertical => Offset(0, offset.dy.clamp(-140.0, 0.0)),
      null => Offset.zero,
    };
    if (-drag.dx > cancelDistance) {
      HapticFeedback.lightImpact();
      unawaited(cancel());
      return;
    }
    if (-drag.dy > lockDistance) {
      HapticFeedback.selectionClick();
      _phase = VoiceRecordPhase.locked;
      drag = Offset.zero;
    }
    notifyListeners();
  }

  /// Finger lifted.
  Future<void> release() async {
    if (_holdTimer != null) {
      // A tap, not a hold.
      _holdTimer!.cancel();
      _holdTimer = null;
      SnackbarService.info('Hold to record, release to send.');
      return;
    }
    if (_starting) {
      _releasedWhileStarting = true;
      return;
    }
    if (_phase == VoiceRecordPhase.holding) await _finish(send: true);
  }

  /// Send button while locked.
  Future<void> sendLocked() => _finish(send: true);

  /// Slide to cancel, the trash button, or the system taking the touch.
  Future<void> cancel() async {
    if (_holdTimer != null) {
      _holdTimer!.cancel();
      _holdTimer = null;
      return;
    }
    if (_starting) {
      _cancelledWhileStarting = true;
      if (isRecording) {
        _stopTimers();
        _phase = VoiceRecordPhase.idle;
        unawaited(ChatSoundEffects.instance.play(ChatSound.voiceCancel));
        notifyListeners();
      }
      return;
    }
    await _finish(send: false);
  }

  Future<void> _finish({required bool send}) async {
    if (!isRecording) return;
    _stopTimers();
    _phase = VoiceRecordPhase.idle;
    notifyListeners();
    if (!send) {
      await _recorder.cancel();
      unawaited(ChatSoundEffects.instance.play(ChatSound.voiceCancel));
      return;
    }
    final result = await _recorder.stop();
    if (result == null) {
      SnackbarService.info('Hold the mic to record, release to send.');
      return;
    }
    HapticFeedback.lightImpact();
    unawaited(ChatSoundEffects.instance.play(ChatSound.voiceSend));
    onRecorded(result.$1, result.$2);
  }

  void _stopTimers() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _ticker?.cancel();
    _ticker = null;
    _levelSub?.cancel();
    _levelSub = null;
  }

  Future<void> _reset() async {
    _stopTimers();
    _phase = VoiceRecordPhase.idle;
    if (!_disposed) notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTimers();
    unawaited(_recorder.dispose());
    super.dispose();
  }
}

/// The mic button: press and hold to record.
class VoiceRecordButton extends StatefulWidget {
  const VoiceRecordButton({super.key, required this.controller});
  final VoiceRecordController controller;

  @override
  State<VoiceRecordButton> createState() => _VoiceRecordButtonState();
}

class _VoiceRecordButtonState extends State<VoiceRecordButton> {
  Offset? _start;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final holding = c.phase == VoiceRecordPhase.holding;
        final locked = c.phase == VoiceRecordPhase.locked;
        if (locked) {
          return _RoundButton(
            semantics: 'Send voice message',
            icon: Icons.send_rounded,
            onTap: c.sendLocked,
          );
        }
        return Semantics(
          button: true,
          label: 'Hold to record a voice message',
          child: Listener(
            onPointerDown: (e) {
              _start = e.position;
              c.press();
            },
            onPointerMove: (e) {
              final s = _start;
              if (s != null) c.move(e.position - s);
            },
            onPointerUp: (_) {
              _start = null;
              c.release();
            },
            onPointerCancel: (_) {
              _start = null;
              c.cancel();
            },
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (holding)
                  Positioned(
                    bottom: 62,
                    child: _LockHint(
                      progress:
                          (-c.drag.dy / VoiceRecordController.lockDistance)
                              .clamp(0.0, 1.0),
                    ),
                  ),
                AnimatedScale(
                  scale: holding ? 1.35 : 1,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutBack,
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: holding
                            ? const [Color(0xFFF2555A), Color(0xFFD93036)]
                            : const [
                                AppColors.primaryG500,
                                AppColors.primaryG700,
                              ],
                      ),
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LockHint extends StatelessWidget {
  const _LockHint({required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Transform.translate(
      offset: Offset(0, -12 * progress),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              progress >= 1 ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 18,
              color: scheme.primary,
            ),
            const SizedBox(height: 2),
            Icon(
              Icons.keyboard_arrow_up_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.semantics,
    required this.icon,
    required this.onTap,
  });

  final String semantics;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantics,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primaryG500, AppColors.primaryG700],
            ),
          ),
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      ),
    );
  }
}

/// Replaces the text field while recording: timer, live waveform and either
/// "slide to cancel" (holding) or a delete button (locked).
class VoiceRecordingPanel extends StatefulWidget {
  const VoiceRecordingPanel({super.key, required this.controller});
  final VoiceRecordController controller;

  @override
  State<VoiceRecordingPanel> createState() => _VoiceRecordingPanelState();
}

class _VoiceRecordingPanelState extends State<VoiceRecordingPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final locked = c.phase == VoiceRecordPhase.locked;
        final cancelProgress =
            (-c.drag.dx / VoiceRecordController.cancelDistance).clamp(0.0, 1.0);
        return Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.outline.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              if (locked)
                IconButton(
                  tooltip: 'Delete recording',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
                  onPressed: c.cancel,
                )
              else
                // The red dot turns into a trash can as the finger slides
                // left, so it's clear letting go past it deletes the note.
                SizedBox(
                  width: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: 1 - cancelProgress,
                        child: FadeTransition(
                          opacity: _blink,
                          child: const Icon(
                            Icons.fiber_manual_record,
                            color: Color(0xFFE5484D),
                            size: 14,
                          ),
                        ),
                      ),
                      Opacity(
                        opacity: cancelProgress,
                        child: Transform.scale(
                          scale: 0.8 + 0.4 * cancelProgress,
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: scheme.error,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                _fmt(c.elapsed),
                style: AppTextStyle.textSm(
                  color: scheme.onSurface,
                  weight: FontWeight.w600,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: locked
                    ? _LiveWaveform(levels: c.levels, color: scheme.primary)
                    : Opacity(
                        opacity: 1 - cancelProgress * 0.8,
                        child: Transform.translate(
                          offset: Offset(c.drag.dx * 0.5, 0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Icon(
                                Icons.chevron_left_rounded,
                                color: scheme.onSurfaceVariant,
                                size: 20,
                              ),
                              Flexible(
                                child: Text(
                                  'Slide to cancel',
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: AppTextStyle.textSm(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LiveWaveform extends StatelessWidget {
  const _LiveWaveform({required this.levels, required this.color});
  final List<double> levels;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(double.infinity, 26),
      painter: _LivePainter(List.of(levels), color),
    );
  }
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.levels, this.color);
  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bar = 3.0;
    const gap = 2.0;
    final count = (size.width / (bar + gap)).floor();
    final paint = Paint()..color = color;
    // Newest level at the right edge, scrolling left.
    for (var i = 0; i < count; i++) {
      final li = levels.length - count + i;
      final level = li >= 0 ? levels[li] : 0.0;
      final h = (0.12 + level * 0.88) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (bar + gap), (size.height - h) / 2, bar, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}
