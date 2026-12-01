import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

enum DiffLineKind { equal, added, removed }

class DiffLine {
  const DiffLine({
    required this.kind,
    required this.text,
    this.leftLine,
    this.rightLine,
  });

  final DiffLineKind kind;
  final String text;
  final int? leftLine;
  final int? rightLine;
}

/// Computes an intuitive line-by-line LCS diff between [leftText] and [rightText].
List<DiffLine> computeLineDiff(String leftText, String rightText) {
  final left = leftText.split('\n');
  final right = rightText.split('\n');

  if (left.length * right.length > 160000) {
    final result = <DiffLine>[];
    final maxLines = math.max(left.length, right.length);
    for (var i = 0; i < maxLines; i++) {
      final hasL = i < left.length;
      final hasR = i < right.length;
      if (hasL && hasR && left[i] == right[i]) {
        result.add(
          DiffLine(
            kind: DiffLineKind.equal,
            text: left[i],
            leftLine: i + 1,
            rightLine: i + 1,
          ),
        );
      } else {
        if (hasL) {
          result.add(
            DiffLine(
              kind: DiffLineKind.removed,
              text: left[i],
              leftLine: i + 1,
            ),
          );
        }
        if (hasR) {
          result.add(
            DiffLine(
              kind: DiffLineKind.added,
              text: right[i],
              rightLine: i + 1,
            ),
          );
        }
      }
    }
    return result;
  }

  final n = left.length;
  final m = right.length;
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));

  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      if (left[i] == right[j]) {
        dp[i][j] = 1 + dp[i + 1][j + 1];
      } else {
        dp[i][j] = math.max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
  }

  final lines = <DiffLine>[];
  var i = 0;
  var j = 0;
  while (i < n || j < m) {
    if (i < n && j < m && left[i] == right[j]) {
      lines.add(
        DiffLine(
          kind: DiffLineKind.equal,
          text: left[i],
          leftLine: i + 1,
          rightLine: j + 1,
        ),
      );
      i++;
      j++;
    } else if (j < m && (i == n || dp[i][j + 1] >= dp[i + 1][j])) {
      lines.add(
        DiffLine(kind: DiffLineKind.added, text: right[j], rightLine: j + 1),
      );
      j++;
    } else if (i < n) {
      lines.add(
        DiffLine(kind: DiffLineKind.removed, text: left[i], leftLine: i + 1),
      );
      i++;
    }
  }
  return lines;
}

class NoteDiffPage extends StatefulWidget {
  const NoteDiffPage({
    super.key,
    required this.currentTitle,
    required this.currentBody,
    required this.candidates,
    this.currentItemId,
  });

  final String currentTitle;
  final String currentBody;
  final List<LocalItem> candidates;
  final String? currentItemId;

  @override
  State<NoteDiffPage> createState() => _NoteDiffPageState();
}

class _NoteDiffPageState extends State<NoteDiffPage> {
  late LocalItem? _selectedOther;
  bool? _sideBySideOverride;

  @override
  void initState() {
    super.initState();
    _selectedOther = _pickInitialOther();
  }

  LocalItem? _pickInitialOther() {
    final others = widget.candidates
        .where((item) => item.id != widget.currentItemId)
        .toList();
    if (others.isEmpty) return null;

    final currentId = widget.currentItemId;
    if (currentId != null && currentId.startsWith('conflict-')) {
      final parts = currentId.split('-');
      if (parts.length >= 2) {
        final origPrefix = parts[1];
        for (final candidate in others) {
          if (candidate.id == origPrefix ||
              candidate.id.startsWith(origPrefix)) {
            return candidate;
          }
        }
      }
    }
    return others.first;
  }

  String _noteLabel(LocalItem item) {
    final firstLine = item.body.split('\n').first.trim();
    final preview = firstLine.isEmpty
        ? 'Empty note'
        : firstLine.length > 38
        ? '${firstLine.substring(0, 38)}…'
        : firstLine;
    return item.isConflictCopy ? '[Recovered] $preview' : preview;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final others = widget.candidates
        .where((item) => item.id != widget.currentItemId)
        .toList();

    final otherBody = _selectedOther?.body ?? '';
    final diffLines = computeLineDiff(otherBody, widget.currentBody);
    final addedCount = diffLines
        .where((d) => d.kind == DiffLineKind.added)
        .length;
    final removedCount = diffLines
        .where((d) => d.kind == DiffLineKind.removed)
        .length;
    final identical = addedCount == 0 && removedCount == 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Compare Notes'),
        actions: [
          IconButton(
            key: const Key('diff-layout-toggle'),
            tooltip: 'Switch Side-by-Side / Unified view',
            onPressed: () {
              final wide = MediaQuery.sizeOf(context).width >= 720;
              final currentSide = _sideBySideOverride ?? wide;
              setState(() => _sideBySideOverride = !currentSide);
            },
            icon: const Icon(Icons.view_column_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: others.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No other saved notes to compare against yet. Create or sync another note first.',
                    style: theme.textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Card.outlined(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<LocalItem>(
                                    key: const Key('diff-note-selector'),
                                    initialValue: _selectedOther,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Compare against note',
                                      isDense: true,
                                    ),
                                    items: [
                                      for (final item in others)
                                        DropdownMenuItem(
                                          value: item,
                                          child: Text(
                                            _noteLabel(item),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (value) =>
                                        setState(() => _selectedOther = value),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _statBadge(
                                  identical
                                      ? 'Identical content'
                                      : '+$addedCount added',
                                  identical
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFF34D399),
                                ),
                                if (!identical)
                                  _statBadge(
                                    '-$removedCount removed',
                                    const Color(0xFFFB7185),
                                  ),
                                Text(
                                  'Baseline: Left · Draft (${widget.currentTitle}): Right',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final sideBySide =
                            _sideBySideOverride ??
                            (constraints.maxWidth >= 720);
                        return sideBySide
                            ? _buildSideBySide(theme, diffLines)
                            : _buildUnified(theme, diffLines);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          key: const Key('diff-use-other'),
                          onPressed: _selectedOther == null
                              ? null
                              : () => Navigator.pop(
                                  context,
                                  _selectedOther!.body,
                                ),
                          child: const Text('Use Other Version'),
                        ),
                        FilledButton.icon(
                          key: const Key('diff-merge-both'),
                          onPressed: _selectedOther == null || identical
                              ? null
                              : () {
                                  final merged =
                                      '${widget.currentBody}\n\n--- Compared Note ---\n${_selectedOther!.body}';
                                  Navigator.pop(context, merged);
                                },
                          icon: const Icon(Icons.merge_type, size: 18),
                          label: const Text('Merge Both'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildUnified(ThemeData theme, List<DiffLine> lines) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final line = lines[index];
        final (bg, fg, prefix) = switch (line.kind) {
          DiffLineKind.added => (
            const Color(0xFF34D399).withValues(alpha: 0.14),
            const Color(0xFF34D399),
            '+',
          ),
          DiffLineKind.removed => (
            const Color(0xFFFB7185).withValues(alpha: 0.14),
            const Color(0xFFFB7185),
            '-',
          ),
          DiffLineKind.equal => (
            Colors.transparent,
            theme.colorScheme.onSurfaceVariant,
            ' ',
          ),
        };
        final ln =
            (line.rightLine ?? line.leftLine)?.toString().padLeft(2) ?? '  ';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          color: bg,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  '$ln $prefix',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
              Expanded(
                child: SelectableText(
                  line.text.isEmpty ? ' ' : line.text,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    color: line.kind == DiffLineKind.equal
                        ? theme.colorScheme.onSurface
                        : fg,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSideBySide(ThemeData theme, List<DiffLine> lines) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final line = lines[index];
        final leftBg = line.kind == DiffLineKind.removed
            ? const Color(0xFFFB7185).withValues(alpha: 0.14)
            : Colors.transparent;
        final rightBg = line.kind == DiffLineKind.added
            ? const Color(0xFF34D399).withValues(alpha: 0.14)
            : Colors.transparent;

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  color: leftBg,
                  child: Text(
                    line.kind == DiffLineKind.added
                        ? ''
                        : '${line.leftLine?.toString().padLeft(2) ?? '  '}  ${line.text}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      color: line.kind == DiffLineKind.removed
                          ? const Color(0xFFFB7185)
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              VerticalDivider(
                width: 1,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  color: rightBg,
                  child: Text(
                    line.kind == DiffLineKind.removed
                        ? ''
                        : '${line.rightLine?.toString().padLeft(2) ?? '  '}  ${line.text}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      color: line.kind == DiffLineKind.added
                          ? const Color(0xFF34D399)
                          : theme.colorScheme.onSurface,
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

  Widget _statBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
