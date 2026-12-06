import 'package:flutter/services.dart';

/// Pure text and line transformation utilities for the Notepad++ Mobile editor.
/// All transforms return a new [TextEditingValue] so UndoHistory remains intact.
class NoteTextTools {
  const NoteTextTools._();

  static ({int start, int end, bool wasWholeNote}) _targetRange(
    TextEditingValue value, {
    required bool fallbackToLine,
  }) {
    final text = value.text;
    final sel = value.selection;
    if (sel.isValid && !sel.isCollapsed) {
      return (start: sel.start, end: sel.end, wasWholeNote: false);
    }
    if (!fallbackToLine || text.isEmpty) {
      return (start: 0, end: text.length, wasWholeNote: true);
    }
    final offset = (sel.isValid ? sel.baseOffset : text.length).clamp(
      0,
      text.length,
    );
    final lineStart = offset > 0 ? text.lastIndexOf('\n', offset - 1) + 1 : 0;
    var lineEnd = text.indexOf('\n', offset);
    if (lineEnd == -1) lineEnd = text.length;
    return (start: lineStart, end: lineEnd, wasWholeNote: false);
  }

  static ({int start, int end}) _lineBlockRange(TextEditingValue value) {
    final text = value.text;
    final sel = value.selection;
    final rawStart = sel.isValid
        ? sel.start.clamp(0, text.length)
        : text.length;
    final rawEnd = sel.isValid ? sel.end.clamp(0, text.length) : text.length;

    final lineStart = rawStart > 0
        ? text.lastIndexOf('\n', rawStart - 1) + 1
        : 0;
    var effectiveEnd = rawEnd;
    if (!sel.isCollapsed &&
        effectiveEnd > lineStart &&
        text[effectiveEnd - 1] == '\n') {
      effectiveEnd--;
    }
    var lineEnd = text.indexOf('\n', effectiveEnd);
    if (lineEnd == -1) lineEnd = text.length;
    return (start: lineStart, end: lineEnd);
  }

  static TextEditingValue transformCase(
    TextEditingValue value,
    String Function(String input) transform,
  ) {
    final range = _targetRange(value, fallbackToLine: true);
    if (range.start == range.end) return value;
    final slice = value.text.substring(range.start, range.end);
    final updated = transform(slice);
    final nextText = value.text.replaceRange(range.start, range.end, updated);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: range.start,
        extentOffset: range.start + updated.length,
      ),
    );
  }

  static String toTitleCase(String input) {
    final buffer = StringBuffer();
    var capitalizeNext = true;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      final isSeparator = RegExp(r'[\s_\-/.,;:!?()\[\]{}]').hasMatch(ch);
      if (isSeparator) {
        buffer.write(ch);
        capitalizeNext = true;
      } else if (capitalizeNext) {
        buffer.write(ch.toUpperCase());
        capitalizeNext = false;
      } else {
        buffer.write(ch.toLowerCase());
      }
    }
    return buffer.toString();
  }

  static String toSnakeCase(String input) {
    return input
        .split('\n')
        .map(
          (line) => line
              .trim()
              .replaceAllMapped(
                RegExp(r'([a-z0-9])([A-Z])'),
                (m) => '${m[1]}_${m[2]}',
              )
              .replaceAll(RegExp(r'[\s\-]+'), '_')
              .replaceAll(RegExp(r'_+'), '_')
              .toLowerCase(),
        )
        .join('\n');
  }

  static TextEditingValue duplicateLine(TextEditingValue value) {
    final text = value.text;
    final block = _lineBlockRange(value);
    final slice = text.substring(block.start, block.end);
    final insertion = '\n$slice';
    final nextText = text.replaceRange(block.end, block.end, insertion);
    final nextStart = block.end + 1;
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: nextStart,
        extentOffset: nextStart + slice.length,
      ),
    );
  }

  static TextEditingValue deleteLine(TextEditingValue value) {
    final text = value.text;
    if (text.isEmpty) return value;
    final block = _lineBlockRange(value);
    var removeStart = block.start;
    var removeEnd = block.end;
    if (removeEnd < text.length && text[removeEnd] == '\n') {
      removeEnd++;
    } else if (removeStart > 0 && text[removeStart - 1] == '\n') {
      removeStart--;
    }
    final nextText = text.replaceRange(removeStart, removeEnd, '');
    final cursor = removeStart.clamp(0, nextText.length);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }

  static TextEditingValue moveLineUp(TextEditingValue value) {
    final text = value.text;
    final block = _lineBlockRange(value);
    if (block.start == 0) return value;

    final prevLineEnd = block.start - 1;
    final prevLineStart = prevLineEnd > 0
        ? text.lastIndexOf('\n', prevLineEnd - 1) + 1
        : 0;

    final prevSlice = text.substring(prevLineStart, prevLineEnd);
    final curSlice = text.substring(block.start, block.end);
    final swapped = '$curSlice\n$prevSlice';
    final nextText = text.replaceRange(prevLineStart, block.end, swapped);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: prevLineStart,
        extentOffset: prevLineStart + curSlice.length,
      ),
    );
  }

  static TextEditingValue moveLineDown(TextEditingValue value) {
    final text = value.text;
    final block = _lineBlockRange(value);
    if (block.end >= text.length) return value;

    final nextLineStart = block.end + 1;
    var nextLineEnd = text.indexOf('\n', nextLineStart);
    if (nextLineEnd == -1) nextLineEnd = text.length;

    final curSlice = text.substring(block.start, block.end);
    final nextSlice = text.substring(nextLineStart, nextLineEnd);
    final swapped = '$nextSlice\n$curSlice';
    final nextText = text.replaceRange(block.start, nextLineEnd, swapped);
    final newStart = block.start + nextSlice.length + 1;
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: newStart,
        extentOffset: newStart + curSlice.length,
      ),
    );
  }

  static TextEditingValue sortLines(
    TextEditingValue value, {
    bool ascending = true,
  }) {
    final range = _targetRange(value, fallbackToLine: false);
    final slice = value.text.substring(range.start, range.end);
    final lines = slice.split('\n');
    if (lines.length < 2) return value;
    lines.sort((a, b) {
      final cmp = a.toLowerCase().compareTo(b.toLowerCase());
      return ascending ? cmp : -cmp;
    });
    final sorted = lines.join('\n');
    final nextText = value.text.replaceRange(range.start, range.end, sorted);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: range.start,
        extentOffset: range.start + sorted.length,
      ),
    );
  }

  static TextEditingValue removeBlankLines(TextEditingValue value) {
    final range = _targetRange(value, fallbackToLine: false);
    final slice = value.text.substring(range.start, range.end);
    final kept = slice
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .join('\n');
    final nextText = value.text.replaceRange(range.start, range.end, kept);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: range.start + kept.length),
    );
  }
}
