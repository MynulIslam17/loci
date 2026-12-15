import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/app_colors.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/main_nav/presentation/widgets/ios_glass_bottom_nav_bar.dart';
import 'package:loci/shared/models/post_card_view_model.dart';
import 'package:loci/shared/widgets/feed/poll_bar.dart';
import 'package:loci/shared/widgets/business_avatar.dart';
import 'package:percent_indicator/linear_percent_indicator.dart';

class PollBottomSheet extends StatefulWidget {
  final String? pollQuestion;
  final int totalVotes;
  final List<PostPollOption> options;
  final String? currentUserId;
  final void Function(String optionId)? onVote;

  /// Opens the business an option names (Loci profile or Google place).
  final void Function(PostPollOption option)? onOpenBusiness;

  /// Whether the viewer may remove [option]; null hides "Remove".
  final bool Function(PostPollOption option)? canDeleteOption;
  final Future<bool> Function(PostPollOption option)? onDeleteOption;

  const PollBottomSheet({
    super.key,
    required this.pollQuestion,
    required this.totalVotes,
    required this.options,
    this.currentUserId,
    this.onVote,
    this.onOpenBusiness,
    this.canDeleteOption,
    this.onDeleteOption,
  });

  static void show(
    BuildContext context,
    PostCardViewModel viewModel, {
    String? currentUserId,
    void Function(String optionId)? onVote,
    void Function(PostPollOption option)? onOpenBusiness,
    bool Function(PostPollOption option)? canDeleteOption,
    Future<bool> Function(PostPollOption option)? onDeleteOption,
  }) {
    final options = viewModel.pollOptions;
    if (options == null || options.isEmpty) return;

    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => PollBottomSheet(
        pollQuestion: viewModel.text,
        totalVotes: viewModel.totalVotes,
        options: options,
        currentUserId: currentUserId,
        onVote: onVote,
        onOpenBusiness: onOpenBusiness,
        canDeleteOption: canDeleteOption,
        onDeleteOption: onDeleteOption,
      ),
    ).whenComplete(() => FocusManager.instance.primaryFocus?.unfocus());
  }

  @override
  State<PollBottomSheet> createState() => _PollBottomSheetState();
}

class _PollBottomSheetState extends State<PollBottomSheet> {
  final _selectedId = RxnString();
  String? _myVotedOptionId;

  /// Options and total shown here; a removed option leaves the list in
  /// place (the sheet stays open).
  late final _options = <PostPollOption>[...widget.options].obs;
  late final _totalVotes = widget.totalVotes.obs;

  /// Option whose removal is in flight (shows a spinner on its bin).
  final _removingId = RxnString();

  Future<void> _remove(PostPollOption opt) async {
    if (_removingId.value != null) return;
    _removingId.value = opt.id;
    final ok = await widget.onDeleteOption!(opt);
    if (!mounted) return;
    _removingId.value = null;
    if (!ok) return;
    _options.removeWhere((o) => o.id == opt.id);
    _totalVotes.value = (_totalVotes.value - opt.voteCount).clamp(0, 1 << 31);
    if (_selectedId.value == opt.id) _selectedId.value = null;
    if (_myVotedOptionId == opt.id) _myVotedOptionId = null;
    if (_options.isEmpty) Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    if (widget.currentUserId != null && widget.currentUserId!.isNotEmpty) {
      _myVotedOptionId = widget.options
          .where(
            (opt) => opt.voters.any((v) => v.userId == widget.currentUserId),
          )
          .map((opt) => opt.id)
          .firstOrNull;
    }
    _selectedId.value = _myVotedOptionId;
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.85;
    final bottomPad = 20 + IosGlassBottomNavBar.overlayBottomInset(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (widget.pollQuestion != null) ...[
              Text(
                widget.pollQuestion!,
                style: AppTextStyle.textMd(weight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
            ],
            Obx(
              () => Text(
                '${_totalVotes.value} total '
                '${_totalVotes.value == 1 ? 'vote' : 'votes'}',
                style: AppTextStyle.textXs(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Flexible(
              child: Obx(() {
                // Read the observable synchronously so this Obx subscribes to
                // it — itemBuilder runs during layout, after this builder
                // returns, so reads there don't register (GetX would throw
                // "improper use of GetX" with no synchronous observable).
                final selectedId = _selectedId.value;
                final options = _options.toList();
                final totalVotes = _totalVotes.value;
                final removingId = _removingId.value;
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const ClampingScrollPhysics(),
                  itemCount: options.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) {
                    final opt = options[index];
                    final isSelected = selectedId == opt.id;
                    final percent = totalVotes > 0
                        ? (opt.voteCount / totalVotes).clamp(0.0, 1.0)
                        : 0.0;

                    return GestureDetector(
                      onTap: () => _selectedId.value = opt.id,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: isSelected
                              ? context.colorScheme.primary.withValues(
                                  alpha: 0.08,
                                )
                              : Colors.transparent,
                          border: Border.all(
                            color: isSelected
                                ? context.colorScheme.primary
                                : context.colorScheme.outlineVariant,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Always show an avatar — neutral storefront
                            // placeholder when the option has no image / logo.
                            BusinessAvatar(imageUrl: opt.image, size: 44),
                            const SizedBox(width: 12),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    opt.text,
                                    style: AppTextStyle.textSm(
                                      weight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isSelected
                                          ? context.colorScheme.primary
                                          : context.colorScheme.onSurface,
                                    ),
                                  ),
                                  if (opt.isLinked &&
                                      widget.onOpenBusiness != null)
                                    _BusinessLink(
                                      onLoci: opt.businessId != null,
                                      onTap: () {
                                        Navigator.pop(context);
                                        widget.onOpenBusiness!(opt);
                                      },
                                    ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: LinearPercentIndicator(
                                          lineHeight: 8,
                                          percent: percent,
                                          backgroundColor: AppColors.base200,
                                          progressColor: isSelected
                                              ? context.colorScheme.primary
                                              : AppColors.primaryG500,
                                          barRadius: const Radius.circular(10),
                                          animation: true,
                                          animationDuration: 600,
                                          padding: EdgeInsets.zero,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${(percent * 100).toStringAsFixed(0)}%',
                                        style: AppTextStyle.textXs(
                                          weight: FontWeight.w600,
                                          color: isSelected
                                              ? context.colorScheme.primary
                                              : context
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (opt.voters.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    VoterStack(voters: opt.voters, size: 26),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              children: [
                                _RadioDot(isSelected: isSelected),
                                if (widget.onDeleteOption != null &&
                                    (widget.canDeleteOption?.call(opt) ??
                                        false))
                                  _RemoveOptionButton(
                                    label: opt.text,
                                    isRemoving: removingId == opt.id,
                                    onRemove: () => _remove(opt),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              }),
            ),
            const SizedBox(height: 24),
            Obx(
              () => SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed:
                      _selectedId.value == null ||
                          _selectedId.value == _myVotedOptionId
                      ? null
                      : () {
                          widget.onVote?.call(_selectedId.value!);
                          Navigator.pop(context);
                        },
                  child: Text(
                    _selectedId.value == _myVotedOptionId &&
                            _myVotedOptionId != null
                        ? 'Already Voted'
                        : _myVotedOptionId != null
                        ? 'Change Vote'
                        : 'Vote',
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

class _RadioDot extends StatelessWidget {
  final bool isSelected;

  const _RadioDot({required this.isSelected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected
              ? context.colorScheme.primary
              : context.colorScheme.outline,
          width: 2,
        ),
      ),
      child: isSelected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colorScheme.primary,
                ),
              ),
            )
          : null,
    );
  }
}

/// "On Loci ›" / "Not on Loci yet ›" under an option that names a business.
class _BusinessLink extends StatelessWidget {
  const _BusinessLink({required this.onLoci, required this.onTap});

  final bool onLoci;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final color = onLoci ? colors.primary : colors.onSurfaceVariant;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              onLoci ? Icons.verified_rounded : Icons.place_outlined,
              size: 12,
              color: color,
            ),
            const SizedBox(width: 3),
            Text(
              onLoci ? 'On Loci · View' : 'Not on Loci yet · View',
              style: AppTextStyle.textXs(color: color, weight: FontWeight.w600),
            ),
            Icon(Icons.chevron_right_rounded, size: 14, color: color),
          ],
        ),
      ),
    );
  }
}

/// Small bin under the radio dot, with a confirm step.
class _RemoveOptionButton extends StatelessWidget {
  const _RemoveOptionButton({
    required this.label,
    required this.onRemove,
    this.isRemoving = false,
  });

  final String label;
  final VoidCallback onRemove;
  final bool isRemoving;

  @override
  Widget build(BuildContext context) {
    if (isRemoving) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      tooltip: 'Remove option',
      visualDensity: VisualDensity.compact,
      icon: Icon(
        Icons.delete_outline,
        size: 20,
        color: context.colorScheme.error,
      ),
      onPressed: () => showDeleteDialog(
        context: context,
        title: 'Remove option',
        message: 'Remove "$label" from this poll? Its votes are removed too.',
        confirmLabel: 'Remove',
        onDelete: onRemove,
      ),
    );
  }
}
