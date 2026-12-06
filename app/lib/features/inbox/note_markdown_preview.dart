import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lightweight, offline-safe Markdown preview for PACT plain-text notes.
/// Supports headings, fenced code blocks (with 1-tap copy), interactive task
/// checkboxes, bulleted lists, blockquotes, horizontal rules, bold, italic, and
/// inline code without external package dependencies.
class NoteMarkdownPreview extends StatelessWidget {
  const NoteMarkdownPreview({
    super.key,
    required this.markdown,
    this.textAlign = TextAlign.left,
    this.onToggleTaskLine,
  });

  final String markdown;
  final TextAlign textAlign;
  final void Function(int lineIndex)? onToggleTaskLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (markdown.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Nothing to preview yet. Switch back to Edit to start writing.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final blocks = _parseBlocks(markdown);
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: blocks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _buildBlock(context, blocks[index]),
    );
  }

  Widget _buildBlock(BuildContext context, _MdBlock block) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    switch (block) {
      case _MdCodeBlock():
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF06090F) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.35,
                  ),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(10),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      block.language.isEmpty
                          ? 'CODE'
                          : block.language.toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () async {
                        await Clipboard.setData(
                          ClipboardData(text: block.code),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied code block')),
                          );
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_outlined, size: 13),
                            SizedBox(width: 4),
                            Text(
                              'Copy',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  block.code,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    height: 1.45,
                    color: isDark
                        ? const Color(0xFF7DD3FC)
                        : const Color(0xFF0369A1),
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdRuleBlock():
        return Divider(
          height: 16,
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        );

      case _MdHeadingBlock():
        final style = switch (block.level) {
          1 => theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
          2 => theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
          _ => theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        };
        return SelectableText.rich(
          _parseInline(block.text, style, theme),
          textAlign: textAlign,
        );

      case _MdQuoteBlock():
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(10),
            ),
            border: Border(
              left: BorderSide(color: theme.colorScheme.primary, width: 3),
            ),
          ),
          child: SelectableText.rich(
            _parseInline(
              block.text,
              theme.textTheme.bodyMedium?.copyWith(
                fontStyle: FontStyle.italic,
                height: 1.45,
              ),
              theme,
            ),
            textAlign: textAlign,
          ),
        );

      case _MdTaskBlock():
        return InkWell(
          key: Key('md-task-line-${block.lineIndex}'),
          borderRadius: BorderRadius.circular(8),
          onTap: onToggleTaskLine == null
              ? null
              : () => onToggleTaskLine!(block.lineIndex),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  block.checked
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 20,
                  color: block.checked
                      ? const Color(0xFF34D399)
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    _parseInline(
                      block.text,
                      theme.textTheme.bodyLarge?.copyWith(
                        decoration: block.checked
                            ? TextDecoration.lineThrough
                            : null,
                        color: block.checked
                            ? theme.colorScheme.onSurfaceVariant
                            : null,
                      ),
                      theme,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      case _MdBulletBlock():
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 8),
              child: Text(
                block.prefix,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            Expanded(
              child: SelectableText.rich(
                _parseInline(block.text, theme.textTheme.bodyLarge, theme),
              ),
            ),
          ],
        );

      case _MdParagraphBlock():
        return SelectableText.rich(
          _parseInline(
            block.text,
            theme.textTheme.bodyLarge?.copyWith(height: 1.48),
            theme,
          ),
          textAlign: textAlign,
        );
    }
  }

  List<_MdBlock> _parseBlocks(String input) {
    final lines = input.split('\n');
    final blocks = <_MdBlock>[];
    var i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        final lang = trimmed.substring(3).trim();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(_MdCodeBlock(language: lang, code: codeLines.join('\n')));
        continue;
      }

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      if (trimmed == '---' || trimmed == '***' || trimmed == '___') {
        blocks.add(const _MdRuleBlock());
        i++;
        continue;
      }

      final headingMatch = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(trimmed);
      if (headingMatch != null) {
        blocks.add(
          _MdHeadingBlock(
            level: headingMatch.group(1)!.length,
            text: headingMatch.group(2)!,
          ),
        );
        i++;
        continue;
      }

      if (trimmed.startsWith('>')) {
        blocks.add(_MdQuoteBlock(trimmed.substring(1).trimLeft()));
        i++;
        continue;
      }

      final taskMatch = RegExp(r'^(?:-\s+|\*\s+)?\[([ xX])\]\s*(.*)$')
          .firstMatch(trimmed);
      if (taskMatch != null) {
        blocks.add(
          _MdTaskBlock(
            lineIndex: i,
            checked: taskMatch.group(1)!.toLowerCase() == 'x',
            text: taskMatch.group(2)!,
          ),
        );
        i++;
        continue;
      }

      final bulletMatch = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        blocks.add(_MdBulletBlock(prefix: '•', text: bulletMatch.group(1)!));
        i++;
        continue;
      }

      final numMatch = RegExp(r'^(\d+\.)\s+(.*)$').firstMatch(trimmed);
      if (numMatch != null) {
        blocks.add(
          _MdBulletBlock(prefix: numMatch.group(1)!, text: numMatch.group(2)!),
        );
        i++;
        continue;
      }

      blocks.add(_MdParagraphBlock(line));
      i++;
    }

    return blocks;
  }

  TextSpan _parseInline(String text, TextStyle? baseStyle, ThemeData theme) {
    final pattern = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)');
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, match.start), style: baseStyle),
        );
      }
      final token = match.group(0)!;
      if (token.startsWith('`')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: (baseStyle ?? const TextStyle()).copyWith(
              fontFamily: 'monospace',
              backgroundColor: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.6),
              color: theme.colorScheme.primary,
            ),
          ),
        );
      } else if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: (baseStyle ?? const TextStyle()).copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: (baseStyle ?? const TextStyle()).copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
        );
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return TextSpan(style: baseStyle, children: spans);
  }
}

sealed class _MdBlock {
  const _MdBlock();
}

class _MdCodeBlock extends _MdBlock {
  const _MdCodeBlock({required this.language, required this.code});
  final String language;
  final String code;
}

class _MdRuleBlock extends _MdBlock {
  const _MdRuleBlock();
}

class _MdHeadingBlock extends _MdBlock {
  const _MdHeadingBlock({required this.level, required this.text});
  final int level;
  final String text;
}

class _MdQuoteBlock extends _MdBlock {
  const _MdQuoteBlock(this.text);
  final String text;
}

class _MdTaskBlock extends _MdBlock {
  const _MdTaskBlock({
    required this.lineIndex,
    required this.checked,
    required this.text,
  });
  final int lineIndex;
  final bool checked;
  final String text;
}

class _MdBulletBlock extends _MdBlock {
  const _MdBulletBlock({required this.prefix, required this.text});
  final String prefix;
  final String text;
}

class _MdParagraphBlock extends _MdBlock {
  const _MdParagraphBlock(this.text);
  final String text;
}
