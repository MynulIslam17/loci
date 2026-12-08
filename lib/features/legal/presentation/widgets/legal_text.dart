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

/// Blocks grouped under their `## ` heading. Blocks before the first heading
/// form the introduction (heading null).
class LegalSection {
  const LegalSection(this.heading, this.blocks);
  final String? heading;
  final List<LegalBlock> blocks;
}

List<LegalSection> groupLegalSections(List<LegalBlock> blocks) {
  final sections = <LegalSection>[];
  String? heading;
  var current = <LegalBlock>[];
  void close() {
    if (heading != null || current.isNotEmpty) {
      sections.add(LegalSection(heading, current));
    }
  }

  for (final b in blocks) {
    if (b is LegalTitle) continue; // the page header shows the title
    if (b is LegalHeading) {
      close();
      heading = b.text;
      current = [];
    } else {
      current.add(b);
    }
  }
  close();
  return sections;
}

/// The legal text as an introduction followed by one card per section.
class LegalText extends StatelessWidget {
  const LegalText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final sections = groupLegalSections(parseLegalText(text));
    var number = 0;
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final section in sections)
            if (section.heading == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: _Blocks(section.blocks),
              )
            else
              _SectionCard(number: ++number, section: section),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.number, required this.section});

  final int number;
  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outline.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$number',
                  style: AppTextStyle.textXs(
                    color: colors.primary,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  section.heading!,
                  style: AppTextStyle.textMd(
                    color: colors.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _Blocks(section.blocks),
        ],
      ),
    );
  }
}

class _Blocks extends StatelessWidget {
  const _Blocks(this.blocks);

  final List<LegalBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final body = AppTextStyle.textSm(
      color: colors.onSurfaceVariant,
    ).copyWith(height: 1.55);
    final children = <Widget>[];
    for (final block in blocks) {
      switch (block) {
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
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(top: 8, right: 10, left: 2),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Expanded(child: Text(item, style: body)),
                  ],
                ),
              ),
            );
          }
          children.add(const SizedBox(height: 2));
        case LegalTitle() || LegalHeading():
          break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
