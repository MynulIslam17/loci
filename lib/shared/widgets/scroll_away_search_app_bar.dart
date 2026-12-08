import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';

/// State for a page whose search field scrolls away under the app bar.
///
/// While the page's own search field is visible, the app bar shows the
/// title. Once it has scrolled away, the app bar offers a search icon that
/// opens a compact field in place of the title. Scrolling back to the top
/// closes it and hands focus back to the page's field.
///
/// Use with [SearchAppBarTitle] and [SearchAppBarAction]. Create it in
/// `initState`, then call [dispose] in the screen's `dispose`.
class ScrollAwaySearch extends ChangeNotifier {
  ScrollAwaySearch({
    required this.scrollController,
    required this.pageFocusNode,
    this.threshold = 56,
  }) {
    scrollController.addListener(_onScroll);
  }

  /// Scrolls the page (for a [NestedScrollView], its outer controller).
  final ScrollController scrollController;

  /// Focus of the page's own search field.
  final FocusNode pageFocusNode;

  /// Focus of the compact field in the app bar.
  final FocusNode appBarFocusNode = FocusNode();

  /// Scroll offset past which the page's search field counts as gone.
  final double threshold;

  bool _scrolledAway = false;
  bool _open = false;

  /// The page's search field has scrolled out of view.
  bool get scrolledAway => _scrolledAway;

  /// The compact app bar field is showing.
  bool get isOpen => _open;

  void _onScroll() {
    final bool away =
        scrollController.hasClients && scrollController.offset > threshold;
    if (away == _scrolledAway) return;
    _scrolledAway = away;
    if (!away && _open) {
      // Back at the top: the page's own search field is visible again.
      final bool wasTyping = appBarFocusNode.hasFocus;
      _open = false;
      if (wasTyping) pageFocusNode.requestFocus();
    }
    notifyListeners();
  }

  void open() {
    _open = true;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_open) appBarFocusNode.requestFocus();
    });
  }

  void close() {
    appBarFocusNode.unfocus();
    _open = false;
    notifyListeners();
  }

  /// Drops focus from both fields (e.g. before opening another screen, so
  /// the keyboard doesn't come back on return).
  void unfocusAll() {
    pageFocusNode.unfocus();
    appBarFocusNode.unfocus();
  }

  @override
  void dispose() {
    scrollController.removeListener(_onScroll);
    appBarFocusNode.dispose();
    super.dispose();
  }
}

/// App bar title that turns into a compact search field while
/// [search] is open. It shares [controller] with the page's search field,
/// so the query is the same in both places.
class SearchAppBarTitle extends StatelessWidget {
  const SearchAppBarTitle({
    super.key,
    required this.search,
    required this.title,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final ScrollAwaySearch search;
  final String title;
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SizeTransition(
            sizeFactor: animation,
            axis: Axis.horizontal,
            alignment: AlignmentDirectional.centerEnd,
            child: child,
          ),
        ),
        child: search.isOpen
            ? AppBarSearchField(
                key: const ValueKey('search'),
                controller: controller,
                focusNode: search.appBarFocusNode,
                hintText: hintText,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                onClear: onClear,
              )
            : Text(
                title,
                key: const ValueKey('title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.textLg(
                  color: colorScheme.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
      ),
    );
  }
}

/// App bar action paired with [SearchAppBarTitle]: a search icon once the
/// page's field has scrolled away, "Cancel" while the compact field is open,
/// and nothing otherwise.
class SearchAppBarAction extends StatelessWidget {
  const SearchAppBarAction({
    super.key,
    required this.search,
    required this.tooltip,
  });

  final ScrollAwaySearch search;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: animation,
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: search.isOpen
            ? TextButton(
                key: const ValueKey('cancel'),
                onPressed: search.close,
                child: const Text('Cancel'),
              )
            : search.scrolledAway
            ? IconButton(
                key: const ValueKey('icon'),
                tooltip: tooltip,
                icon: Icon(Icons.search_rounded, color: colorScheme.onSurface),
                onPressed: search.open,
              )
            : const SizedBox(key: ValueKey('none'), width: 8),
      ),
    );
  }
}

/// Compact pill search field for the app bar.
class AppBarSearchField extends StatelessWidget {
  const AppBarSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final OutlineInputBorder idleBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide(color: colorScheme.outline.withValues(alpha: .5)),
    );
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: AppTextStyle.textSm(color: colorScheme.onSurface),
        cursorColor: colorScheme.primary,
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
          filled: true,
          fillColor: colorScheme.surfaceContainerHigh,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: colorScheme.primary,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear',
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    onPressed: onClear,
                  ),
          ),
          border: idleBorder,
          enabledBorder: idleBorder,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
          ),
        ),
      ),
    );
  }
}
