import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';

/// Filled, borderless search pill used by the chat list and the new-chat
/// picker. Shows a clear button while there is text.
class ChatSearchField extends StatelessWidget {
  const ChatSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.focusNode,
    this.onClear,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClear;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? scheme.surfaceContainerHigh : const Color(0xFFF1F3F5);
    return SizedBox(
      height: 42,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        cursorColor: scheme.primary,
        style: AppTextStyle.textSm(color: scheme.onSurface),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: fill,
          hintText: hintText,
          hintStyle: AppTextStyle.textSm(color: scheme.onSurfaceVariant),
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.cancel_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                      onClear?.call();
                    },
                  ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: scheme.primary.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }
}
