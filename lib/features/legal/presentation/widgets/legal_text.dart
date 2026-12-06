import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';

/// One block of legal text.
sealed class LegalBlock {
  const LegalBlock();
}

class LegalTitle extends LegalBlock {
  const LegalTitle(this.text);
  final String text;
}

class LegalHeading extends LegalBlock {
  const LegalHeading(this.text);
  final String text;
}

class LegalParagraph extends LegalBlock {
  const LegalParagraph(this.text);
  final String text;
}

class LegalList extends LegalBlock {
  const LegalList(this.items);
  final List<String> items;
}

/// Splits the backend's legal text format into blocks. The same format is
/// rendered as HTML by the backend's `/privacy` web page (legal.web.ts).
List<LegalBlock> parseLegalText(String text) {
  final blocks = <LegalBlock>[];
  var paragraph = <String>[];
  var list = <String>[];
  void flush() {
    if (paragraph.isNotEmpty) blocks.add(LegalParagraph(paragraph.join(' ')));
    if (list.isNotEmpty) blocks.add(LegalList(list));
    paragraph = [];
    list = [];
  }

  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      flush();
    } else if (line.startsWith('## ')) {
      flush();
      blocks.add(LegalHeading(line.substring(3)));
    } else if (line.startsWith('# ')) {
      flush();
      blocks.add(LegalTitle(line.substring(2)));
    } else if (line.startsWith('- ')) {
      if (paragraph.isNotEmpty) flush();
      list.add(line.substring(2));
    } else {
      if (list.isNotEmpty) flush();
      paragraph.add(line);
    }
  }
  flush();
  return blocks;
}

class LegalText extends StatelessWidget {
  const LegalText(this.text, {super.key, this.skipTitle = false});

  final String text;

  /// Leave out `# ` titles (the app bar already shows the page name).
  final bool skipTitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final body = AppTextStyle.textSm(color: colors.onSurfaceVariant);
    final children = <Widget>[];
    for (final block in parseLegalText(text)) {
      switch (block) {
        case LegalTitle(:final text):
          if (skipTitle) continue;
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                text,
                style: AppTextStyle.textXl(
                  color: colors.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          );
        case LegalHeading(:final text):
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Text(
                text,
                style: AppTextStyle.textLg(
                  color: colors.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          );
        case LegalParagraph(:final text):
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(text, style: body),
            ),
          );
        case LegalList(:final items):
          for (final item in items) {
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 6, left: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: body),
                    Expanded(child: Text(item, style: body)),
                  ],
                ),
              ),
            );
          }
          children.add(const SizedBox(height: 4));
      }
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
