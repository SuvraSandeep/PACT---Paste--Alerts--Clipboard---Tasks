import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/appearance_settings.dart';
import 'txt_file_service.dart';

/// A specialized TextEditingController that supports live search match counting
/// and color-coded highlight rendering via [buildTextSpan].
class NoteEditingController extends TextEditingController {
  NoteEditingController({super.text});

  String _searchQuery = '';
  String _replaceQuery = '';
  bool _matchCase = false;
  int _currentMatchIndex = -1;
  final List<TextRange> _matches = [];

  String get searchQuery => _searchQuery;
  String get replaceQuery => _replaceQuery;
  bool get matchCase => _matchCase;
  int get currentMatchIndex => _currentMatchIndex;
  List<TextRange> get matches => List.unmodifiable(_matches);
  int get matchCount => _matches.length;

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _updateMatches();
  }

  void setReplaceQuery(String query) {
    _replaceQuery = query;
  }

  void setMatchCase(bool value) {
    if (_matchCase == value) return;
    _matchCase = value;
    _updateMatches();
  }

  void clearSearch() {
    _searchQuery = '';
    _replaceQuery = '';
    _currentMatchIndex = -1;
    _matches.clear();
    notifyListeners();
  }

  void _updateMatches() {
    _matches.clear();
    if (_searchQuery.isEmpty) {
      _currentMatchIndex = -1;
      notifyListeners();
      return;
    }

    final content = text;
    final query = _matchCase ? _searchQuery : _searchQuery.toLowerCase();
    final source = _matchCase ? content : content.toLowerCase();

    var start = 0;
    while (start < source.length) {
      final index = source.indexOf(query, start);
      if (index == -1) break;
      _matches.add(TextRange(start: index, end: index + query.length));
      start = index + (query.isEmpty ? 1 : query.length);
    }

    if (_matches.isEmpty) {
      _currentMatchIndex = -1;
    } else if (_currentMatchIndex < 0 ||
        _currentMatchIndex >= _matches.length) {
      _currentMatchIndex = 0;
    }
    notifyListeners();
  }

  void nextMatch() {
    if (_matches.isEmpty) return;
    _currentMatchIndex = (_currentMatchIndex + 1) % _matches.length;
    _selectCurrentMatch();
    notifyListeners();
  }

  void previousMatch() {
    if (_matches.isEmpty) return;
    _currentMatchIndex =
        (_currentMatchIndex - 1 + _matches.length) % _matches.length;
    _selectCurrentMatch();
    notifyListeners();
  }

  void _selectCurrentMatch() {
    if (_currentMatchIndex < 0 || _currentMatchIndex >= _matches.length) return;
    final match = _matches[_currentMatchIndex];
    selection = TextSelection(baseOffset: match.start, extentOffset: match.end);
  }

  bool replaceCurrent() {
    if (_currentMatchIndex < 0 || _currentMatchIndex >= _matches.length) {
      return false;
    }
    final match = _matches[_currentMatchIndex];
    final current = text;
    final newText = current.replaceRange(match.start, match.end, _replaceQuery);
    final nextOffset = match.start + _replaceQuery.length;

    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _updateMatches();
    if (_matches.isNotEmpty) {
      if (_currentMatchIndex >= _matches.length) {
        _currentMatchIndex = 0;
      }
      _selectCurrentMatch();
    }
    return true;
  }

  int replaceAll() {
    if (_matches.isEmpty) return 0;
    final count = _matches.length;
    if (_matchCase) {
      text = text.replaceAll(_searchQuery, _replaceQuery);
    } else {
      text = text.replaceAll(
        RegExp(RegExp.escape(_searchQuery), caseSensitive: false),
        _replaceQuery,
      );
    }
    clearSearch();
    return count;
  }

  @override
  set value(TextEditingValue newValue) {
    final textChanged = newValue.text != text;
    super.value = newValue;
    if (textChanged && _searchQuery.isNotEmpty) {
      _updateMatches();
    }
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_searchQuery.isEmpty || _matches.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final spans = <InlineSpan>[];
    final content = text;
    var cursor = 0;

    for (var i = 0; i < _matches.length; i++) {
      final match = _matches[i];
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: content.substring(cursor, match.start), style: style),
        );
      }

      final isActive = i == _currentMatchIndex;
      final highlightColor = isActive
          ? const Color(0xFF00E5FF).withValues(alpha: 0.55)
          : const Color(0xFFFFB300).withValues(alpha: 0.35);

      spans.add(
        TextSpan(
          text: content.substring(match.start, match.end),
          style: style?.copyWith(
            backgroundColor: highlightColor,
            fontWeight: isActive ? FontWeight.bold : null,
          ),
        ),
      );

      cursor = match.end;
    }

    if (cursor < content.length) {
      spans.add(TextSpan(text: content.substring(cursor), style: style));
    }

    return TextSpan(style: style, children: spans);
  }
}

/// A full-window editor for the current plain-text note format.
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.repository,
    required this.appearance,
    required this.txtFiles,
    this.item,
    this.initialText,
    this.fileName,
  });

  final ItemStore repository;
  final LocalItem? item;
  final AppearanceController appearance;
  final TxtFileService txtFiles;
  final String? initialText;
  final String? fileName;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final NoteEditingController _body = NoteEditingController(
    text: widget.item?.body ?? widget.initialText ?? '',
  );
  late final UndoHistoryController _undoController = UndoHistoryController();
  late final FocusNode _editorFocusNode = FocusNode();
  late final ScrollController _editorScrollController = ScrollController();
  late final ScrollController _gutterScrollController = ScrollController();
  bool _saving = false;
  bool _exporting = false;
  String? _exportedText;
  bool _allowPop = false;
  String? _error;

  bool _showFindBar = false;
  bool _showReplace = false;
  late final TextEditingController _findController = TextEditingController();
  late final TextEditingController _replaceController = TextEditingController();
  late final FocusNode _findFocusNode = FocusNode();
  late final FocusNode _replaceFocusNode = FocusNode();

  void _toggleFindBar() {
    setState(() {
      _showFindBar = !_showFindBar;
      if (!_showFindBar) {
        _body.clearSearch();
        _findController.clear();
        _replaceController.clear();
      } else {
        _findFocusNode.requestFocus();
      }
    });
  }

  void _closeFindBar() {
    setState(() {
      _showFindBar = false;
      _body.clearSearch();
      _findController.clear();
      _replaceController.clear();
    });
  }

  Future<void> _toggleMonospace() async {
    try {
      await widget.appearance.setMonospace(
        !widget.appearance.settings.isMonospace,
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save monospace setting.');
    }
  }

  Future<void> _toggleWordWrap() async {
    try {
      await widget.appearance.setWordWrap(!widget.appearance.settings.wordWrap);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save word wrap setting.');
    }
  }

  Future<void> _toggleLineNumbers() async {
    try {
      await widget.appearance.setShowLineNumbers(
        !widget.appearance.settings.showLineNumbers,
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save line numbers setting.');
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _body.addListener(_onBodyOrSelectionChanged);
    _editorScrollController.addListener(_syncGutterScroll);
  }

  void _syncGutterScroll() {
    if (!_gutterScrollController.hasClients ||
        !_editorScrollController.hasClients) {
      return;
    }
    final target = _editorScrollController.offset.clamp(
      0.0,
      _gutterScrollController.position.maxScrollExtent,
    );
    if ((_gutterScrollController.offset - target).abs() > 0.5) {
      _gutterScrollController.jumpTo(target);
    }
  }

  void _onBodyOrSelectionChanged() {
    if (mounted) setState(() {});
  }

  bool get _dirty => widget.item == null
      ? _body.text.isNotEmpty && _body.text != _exportedText
      : _body.text != widget.item!.body;

  void _closeWithResult(bool saved) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, saved);
    });
  }

  Future<void> _requestClose() async {
    if (_saving || _exporting) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('This note has not been saved.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _closeWithResult(false);
  }

  Future<void> _save() async {
    if (_saving || _exporting) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final item = widget.item;
      if (item == null) {
        await widget.repository.createText(_body.text);
      } else if (_dirty) {
        await widget.repository.updateText(item.id, _body.text);
      }
      if (!mounted) return;
      _closeWithResult(true);
    } on ArgumentError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save. Your changes are still here.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exportTxt() async {
    if (_exporting || _saving) return;
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final name =
          widget.fileName ??
          (_body.text.split('\n').first.trim().isEmpty
              ? 'PACT-note.txt'
              : _body.text.split('\n').first.trim());
      final exported = await widget.txtFiles.saveAs(name, _body.text);
      if (!mounted) return;
      if (exported) {
        setState(() => _exportedText = _body.text);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Saved a .txt copy. PACT notes are saved separately.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'Could not save the .txt file. Your text is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _align(PactTextAlignment value) async {
    try {
      await widget.appearance.setAlignment(value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save alignment. Try again.');
      }
    }
  }

  @override
  void dispose() {
    _body.removeListener(_onBodyOrSelectionChanged);
    _editorScrollController.removeListener(_syncGutterScroll);
    _editorScrollController.dispose();
    _gutterScrollController.dispose();
    _body.dispose();
    _undoController.dispose();
    _editorFocusNode.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _findFocusNode.dispose();
    _replaceFocusNode.dispose();
    super.dispose();
  }

  int get _cursorLine {
    final selection = _body.selection;
    if (!selection.isValid || selection.baseOffset <= 0) return 1;
    final text = _body.text;
    final offset = selection.baseOffset.clamp(0, text.length);
    var line = 1;
    for (var i = 0; i < offset; i++) {
      if (text.codeUnitAt(i) == 10) line++;
    }
    return line;
  }

  int get _cursorCol {
    final selection = _body.selection;
    if (!selection.isValid || selection.baseOffset <= 0) return 1;
    final text = _body.text;
    final offset = selection.baseOffset.clamp(0, text.length);
    if (offset == 0) return 1;
    final lastNewline = text.lastIndexOf('\n', offset - 1);
    if (lastNewline == -1) {
      return offset + 1;
    }
    return offset - lastNewline;
  }

  int get _selectedCharCount {
    final selection = _body.selection;
    if (!selection.isValid || selection.isCollapsed) return 0;
    return (selection.end - selection.start).abs();
  }

  int get _totalLines {
    final text = _body.text;
    if (text.isEmpty) return 1;
    var lines = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) lines++;
    }
    return lines;
  }

  int get _wordCount {
    final text = _body.text;
    var count = 0;
    var inWord = false;
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      final isWhitespace = code <= 32;
      if (!isWhitespace && !inWord) {
        inWord = true;
        count++;
      } else if (isWhitespace) {
        inWord = false;
      }
    }
    return count;
  }

  void _undo() {
    _undoController.undo();
    _editorFocusNode.requestFocus();
  }

  void _redo() {
    _undoController.redo();
    _editorFocusNode.requestFocus();
  }

  void _insertTab() {
    final selection = _body.selection;
    final text = _body.text;
    if (!selection.isValid || selection.isCollapsed) {
      final offset = selection.isValid && selection.baseOffset >= 0
          ? selection.baseOffset.clamp(0, text.length)
          : text.length;
      final newText = text.replaceRange(offset, offset, '  ');
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: offset + 2),
      );
    } else {
      final start = selection.start;
      final end = selection.end;
      final lineStart = start > 0 ? text.lastIndexOf('\n', start - 1) + 1 : 0;
      var lineEnd = text.indexOf('\n', end);
      if (lineEnd == -1) lineEnd = text.length;

      final block = text.substring(lineStart, lineEnd);
      final lines = block.split('\n');
      final indentedLines = lines.map((l) => '  $l').join('\n');
      final newText = text.replaceRange(lineStart, lineEnd, indentedLines);
      final addedChars = lines.length * 2;
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection(
          baseOffset: start + 2,
          extentOffset: end + addedChars,
        ),
      );
    }
    _editorFocusNode.requestFocus();
  }

  void _wrapOrInsert(String open, String close) {
    final selection = _body.selection;
    final text = _body.text;
    if (!selection.isValid || selection.baseOffset < 0) {
      _insertString('$open$close');
      return;
    }
    if (selection.isCollapsed) {
      final offset = selection.baseOffset.clamp(0, text.length);
      final newText = text.replaceRange(offset, offset, '$open$close');
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: offset + open.length),
      );
    } else {
      final start = selection.start;
      final end = selection.end;
      final selected = text.substring(start, end);
      final newText = text.replaceRange(start, end, '$open$selected$close');
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection(
          baseOffset: start + open.length,
          extentOffset: end + open.length,
        ),
      );
    }
    _editorFocusNode.requestFocus();
  }

  void _insertString(String str) {
    final selection = _body.selection;
    final text = _body.text;
    if (!selection.isValid || selection.baseOffset < 0) {
      final newText = text + str;
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newText.length),
      );
    } else {
      final start = selection.start;
      final end = selection.end;
      final newText = text.replaceRange(start, end, str);
      _body.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: start + str.length),
      );
    }
    _editorFocusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: _allowPop || (!_dirty && !_saving && !_exporting),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestClose());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to notes',
            icon: const Icon(Icons.arrow_back),
            onPressed: _requestClose,
          ),
          title: Text(
            widget.fileName ??
                (widget.item?.isConflictCopy == true
                    ? 'Review recovered edit'
                    : widget.item == null
                    ? 'New note'
                    : 'Edit note'),
          ),
          actions: [
            IconButton(
              key: const Key('note-editor-search-toggle'),
              tooltip: 'Find & Replace',
              onPressed: _toggleFindBar,
              icon: Icon(
                Icons.search,
                color: _showFindBar ? theme.colorScheme.primary : null,
              ),
            ),
            IconButton(
              tooltip: 'Save as .txt',
              onPressed: _exporting || _saving ? null : _exportTxt,
              icon: const Icon(Icons.save_alt),
            ),
            TextButton.icon(
              onPressed: _saving || _exporting ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildFindBar(theme),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.item?.isConflictCopy == true)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'This copy preserves a competing edit. Compare it with the original note if present. You can keep, merge, or move this copy to Bin after review.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                const Text('Align text'),
                                const SizedBox(width: 12),
                                IconButton(
                                  tooltip: 'Align left',
                                  onPressed: () =>
                                      _align(PactTextAlignment.left),
                                  icon: Icon(
                                    Icons.format_align_left,
                                    color:
                                        widget.appearance.settings.alignment ==
                                            PactTextAlignment.left
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Align center',
                                  onPressed: () =>
                                      _align(PactTextAlignment.center),
                                  icon: Icon(
                                    Icons.format_align_center,
                                    color:
                                        widget.appearance.settings.alignment ==
                                            PactTextAlignment.center
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Align right',
                                  onPressed: () =>
                                      _align(PactTextAlignment.right),
                                  icon: Icon(
                                    Icons.format_align_right,
                                    color:
                                        widget.appearance.settings.alignment ==
                                            PactTextAlignment.right
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                _buildFormatDivider(theme),
                                IconButton(
                                  key: const Key('format-toggle-monospace'),
                                  tooltip:
                                      widget.appearance.settings.isMonospace
                                      ? 'Monospace font (tap for proportional)'
                                      : 'Proportional font (tap for monospace)',
                                  onPressed: _toggleMonospace,
                                  icon: Icon(
                                    Icons.data_array,
                                    color:
                                        widget.appearance.settings.isMonospace
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('format-toggle-word-wrap'),
                                  tooltip: widget.appearance.settings.wordWrap
                                      ? 'Word wrap enabled (tap for no wrap)'
                                      : 'Word wrap disabled (tap for wrap)',
                                  onPressed: _toggleWordWrap,
                                  icon: Icon(
                                    Icons.wrap_text,
                                    color: widget.appearance.settings.wordWrap
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('format-toggle-line-numbers'),
                                  tooltip:
                                      widget.appearance.settings.showLineNumbers
                                      ? 'Hide line numbers'
                                      : 'Show line numbers',
                                  onPressed: _toggleLineNumbers,
                                  icon: Icon(
                                    Icons.format_list_numbered,
                                    color:
                                        widget
                                            .appearance
                                            .settings
                                            .showLineNumbers
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: theme.brightness == Brightness.dark
                                    ? const Color(0xFF080D15)
                                    : const Color(0xFFFFFFFF),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final isMono =
                                      widget.appearance.settings.isMonospace;
                                  final isWrap =
                                      widget.appearance.settings.wordWrap;
                                  final showGutter = widget
                                      .appearance
                                      .settings
                                      .showLineNumbers;

                                  final baseStyle =
                                      theme.textTheme.bodyLarge ??
                                      const TextStyle(fontSize: 15);
                                  final editorStyle = baseStyle.copyWith(
                                    fontFamily: isMono ? 'monospace' : null,
                                    fontSize: 15,
                                    height: 1.48,
                                  );
                                  final editorStrut = StrutStyle.fromTextStyle(
                                    editorStyle,
                                    forceStrutHeight: true,
                                  );

                                  final lines = _body.text.split('\n');
                                  final gutterWidth = !showGutter
                                      ? 0.0
                                      : lines.length >= 1000
                                      ? 50.0
                                      : 40.0;
                                  final viewportWidth =
                                      (constraints.maxWidth - gutterWidth)
                                          .clamp(120.0, double.infinity);

                                  var maxLen = 0;
                                  for (final line in lines) {
                                    if (line.length > maxLen) {
                                      maxLen = line.length;
                                    }
                                  }
                                  final estimatedWidth = (maxLen + 15) * 10.0;
                                  final contentWidth =
                                      estimatedWidth > viewportWidth
                                      ? estimatedWidth
                                      : viewportWidth;
                                  final wrapMaxWidth = (viewportWidth - 24.0)
                                      .clamp(60.0, double.infinity);

                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (showGutter)
                                        _buildGutter(
                                          theme: theme,
                                          lines: lines,
                                          gutterWidth: gutterWidth,
                                          editorStyle: editorStyle,
                                          editorStrut: editorStrut,
                                          isWrap: isWrap,
                                          wrapMaxWidth: wrapMaxWidth,
                                        ),
                                      Expanded(
                                        child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          physics: isWrap
                                              ? const NeverScrollableScrollPhysics()
                                              : const ClampingScrollPhysics(),
                                          child: SizedBox(
                                            width: isWrap
                                                ? viewportWidth
                                                : contentWidth,
                                            child: TextField(
                                              key: const Key(
                                                'note-editor-body',
                                              ),
                                              controller: _body,
                                              focusNode: _editorFocusNode,
                                              scrollController:
                                                  _editorScrollController,
                                              undoController: _undoController,
                                              autofocus: widget.item == null,
                                              expands: true,
                                              minLines: null,
                                              maxLines: null,
                                              maxLength: LocalItemRepository
                                                  .maxBodyLength,
                                              textAlignVertical:
                                                  TextAlignVertical.top,
                                              textAlign: widget
                                                  .appearance
                                                  .settings
                                                  .alignment
                                                  .textAlign,
                                              style: editorStyle,
                                              strutStyle: editorStrut,
                                              onChanged: (_) => setState(() {}),
                                              decoration: const InputDecoration(
                                                filled: false,
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 12,
                                                    ),
                                                hintText: 'Write your note…',
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                                counterText: '',
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildAccessoryBar(theme),
                  _buildStatsBar(theme),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGutter({
    required ThemeData theme,
    required List<String> lines,
    required double gutterWidth,
    required TextStyle editorStyle,
    required StrutStyle editorStrut,
    required bool isWrap,
    required double wrapMaxWidth,
  }) {
    final activeLine = _cursorLine;
    final singleLineHeight =
        (editorStyle.fontSize ?? 15) * (editorStyle.height ?? 1.48);
    final isDark = theme.brightness == Brightness.dark;
    final gutterBg = isDark ? const Color(0xFF06090F) : const Color(0xFFF1F5F9);
    final computeWrapped = isWrap && lines.length <= 1500;

    final rowHeights = List<double>.generate(lines.length, (i) {
      if (!computeWrapped) return singleLineHeight;
      final line = lines[i];
      if (line.isEmpty) return singleLineHeight;
      final painter = TextPainter(
        text: TextSpan(text: line, style: editorStyle),
        strutStyle: editorStrut,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: wrapMaxWidth);
      return painter.height > singleLineHeight
          ? painter.height
          : singleLineHeight;
    });

    return Container(
      key: const Key('note-editor-gutter'),
      width: gutterWidth,
      decoration: BoxDecoration(
        color: gutterBg,
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          controller: _gutterScrollController,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lines.length; i++)
                Container(
                  height: rowHeights[i],
                  alignment: Alignment.topCenter,
                  padding: const EdgeInsets.only(top: 2),
                  decoration: (i + 1) == activeLine
                      ? BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.12,
                          ),
                        )
                      : null,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      fontWeight: (i + 1) == activeLine
                          ? FontWeight.w800
                          : FontWeight.normal,
                      color: (i + 1) == activeLine
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.45,
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAccessoryBar(ThemeData theme) {
    return Container(
      key: const Key('note-editor-accessory-bar'),
      height: 42,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: 0.8,
          ),
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.2),
            width: 0.8,
          ),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        children: [
          ValueListenableBuilder<UndoHistoryValue>(
            valueListenable: _undoController,
            builder: (context, value, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildAccessoryButton(
                    key: const Key('accessory-undo'),
                    tooltip: 'Undo (Ctrl+Z)',
                    onPressed: value.canUndo ? _undo : null,
                    child: Icon(
                      Icons.undo,
                      size: 18,
                      color: value.canUndo
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                    ),
                  ),
                  _buildAccessoryButton(
                    key: const Key('accessory-redo'),
                    tooltip: 'Redo (Ctrl+Y)',
                    onPressed: value.canRedo ? _redo : null,
                    child: Icon(
                      Icons.redo,
                      size: 18,
                      color: value.canRedo
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                    ),
                  ),
                ],
              );
            },
          ),
          _buildAccessoryDivider(theme),
          _buildAccessoryButton(
            key: const Key('accessory-tab'),
            tooltip: 'Insert Tab (2 spaces)',
            onPressed: _insertTab,
            child: const Text(
              '⇥ Tab',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          _buildAccessoryDivider(theme),
          _buildAccessoryButton(
            key: const Key('accessory-parens'),
            tooltip: 'Parentheses ( )',
            onPressed: () => _wrapOrInsert('(', ')'),
            child: const Text(
              '( )',
              style: TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-braces'),
            tooltip: 'Curly Braces { }',
            onPressed: () => _wrapOrInsert('{', '}'),
            child: const Text(
              '{ }',
              style: TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-brackets'),
            tooltip: 'Square Brackets [ ]',
            onPressed: () => _wrapOrInsert('[', ']'),
            child: const Text(
              '[ ]',
              style: TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-chevrons'),
            tooltip: 'Angle Brackets < >',
            onPressed: () => _wrapOrInsert('<', '>'),
            child: const Text(
              '< >',
              style: TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          _buildAccessoryDivider(theme),
          _buildAccessoryButton(
            key: const Key('accessory-double-quote'),
            tooltip: 'Double Quotes "',
            onPressed: () => _wrapOrInsert('"', '"'),
            child: const Text(
              '"',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-single-quote'),
            tooltip: "Single Quote '",
            onPressed: () => _wrapOrInsert("'", "'"),
            child: const Text(
              "'",
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-backtick'),
            tooltip: 'Backtick `',
            onPressed: () => _wrapOrInsert('`', '`'),
            child: const Text(
              '`',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryDivider(theme),
          _buildAccessoryButton(
            key: const Key('accessory-equals'),
            tooltip: 'Equals =',
            onPressed: () => _insertString('='),
            child: const Text(
              '=',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-slash'),
            tooltip: 'Slash /',
            onPressed: () => _insertString('/'),
            child: const Text(
              '/',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-backslash'),
            tooltip: r'Backslash \',
            onPressed: () => _insertString(r'\'),
            child: const Text(
              r'\',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-underscore'),
            tooltip: 'Underscore _',
            onPressed: () => _insertString('_'),
            child: const Text(
              '_',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-colon'),
            tooltip: 'Colon :',
            onPressed: () => _insertString(':'),
            child: const Text(
              ':',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-semicolon'),
            tooltip: 'Semicolon ;',
            onPressed: () => _insertString(';'),
            child: const Text(
              ';',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
          _buildAccessoryButton(
            key: const Key('accessory-dollar'),
            tooltip: r'Dollar $',
            onPressed: () => _insertString(r'$'),
            child: const Text(
              r'$',
              style: TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccessoryButton({
    required Widget child,
    required VoidCallback? onPressed,
    String? tooltip,
    Key? key,
  }) {
    return Tooltip(
      message: tooltip ?? '',
      child: Focus(
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(6),
            onTap: onPressed,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccessoryDivider(ThemeData theme) {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
    );
  }

  Widget _buildFormatDivider(ThemeData theme) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
    );
  }

  Widget _buildFindBar(ThemeData theme) {
    if (!_showFindBar) return const SizedBox.shrink();

    final matchCount = _body.matchCount;
    final currentIdx = _body.currentMatchIndex;
    final matchCountText = _body.searchQuery.isEmpty
        ? ''
        : matchCount == 0
        ? '0 of 0'
        : '${currentIdx + 1} of $matchCount';

    return Container(
      key: const Key('note-editor-find-bar'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.search, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('find-query-field'),
                  controller: _findController,
                  focusNode: _findFocusNode,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Find in note…',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                    border: InputBorder.none,
                  ),
                  onChanged: (val) {
                    _body.setSearchQuery(val);
                    setState(() {});
                  },
                ),
              ),
              if (matchCountText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    matchCountText,
                    key: const Key('find-match-counter'),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: matchCount == 0
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              IconButton(
                key: const Key('find-match-case'),
                tooltip: 'Match case',
                icon: Text(
                  'Aa',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _body.matchCase ? theme.colorScheme.primary : null,
                  ),
                ),
                onPressed: () {
                  _body.setMatchCase(!_body.matchCase);
                  setState(() {});
                },
              ),
              IconButton(
                key: const Key('find-prev-match'),
                tooltip: 'Previous match',
                icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                onPressed: matchCount > 0
                    ? () {
                        _body.previousMatch();
                        setState(() {});
                      }
                    : null,
              ),
              IconButton(
                key: const Key('find-next-match'),
                tooltip: 'Next match',
                icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                onPressed: matchCount > 0
                    ? () {
                        _body.nextMatch();
                        setState(() {});
                      }
                    : null,
              ),
              IconButton(
                key: const Key('find-toggle-replace'),
                tooltip: 'Toggle replace',
                icon: Icon(
                  Icons.find_replace,
                  size: 18,
                  color: _showReplace ? theme.colorScheme.primary : null,
                ),
                onPressed: () => setState(() => _showReplace = !_showReplace),
              ),
              IconButton(
                key: const Key('find-close'),
                tooltip: 'Close search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: _closeFindBar,
              ),
            ],
          ),
          if (_showReplace) ...[
            const Divider(height: 8),
            Row(
              children: [
                const Icon(Icons.edit_note, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('replace-query-field'),
                    controller: _replaceController,
                    focusNode: _replaceFocusNode,
                    decoration: const InputDecoration(
                      hintText: 'Replace with…',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                      border: InputBorder.none,
                    ),
                    onChanged: (val) {
                      _body.setReplaceQuery(val);
                    },
                  ),
                ),
                TextButton(
                  key: const Key('replace-current-button'),
                  onPressed: matchCount > 0
                      ? () {
                          _body.setReplaceQuery(_replaceController.text);
                          final replaced = _body.replaceCurrent();
                          if (replaced && mounted) setState(() {});
                        }
                      : null,
                  child: const Text('Replace'),
                ),
                TextButton(
                  key: const Key('replace-all-button'),
                  onPressed: matchCount > 0
                      ? () {
                          _body.setReplaceQuery(_replaceController.text);
                          final replacedCount = _body.replaceAll();
                          if (mounted) {
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Replaced $replacedCount occurrences.',
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  child: const Text('Replace All'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatsBar(ThemeData theme) {
    final line = _cursorLine;
    final col = _cursorCol;
    final selected = _selectedCharCount;
    final chars = _body.text.length;
    final words = _wordCount;
    final lines = _totalLines;
    final isMono = widget.appearance.settings.isMonospace;
    final isWrap = widget.appearance.settings.wordWrap;

    final lineColText = selected > 0
        ? 'Ln $line, Col $col ($selected sel)'
        : 'Ln $line, Col $col';

    final statsStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
    );

    return Container(
      key: const Key('note-editor-stats-bar'),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.25,
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(lineColText, style: statsStyle),
            _buildStatsDivider(theme),
            Text('$chars chars', style: statsStyle),
            _buildStatsDivider(theme),
            Text('$words words', style: statsStyle),
            _buildStatsDivider(theme),
            Text('$lines lines', style: statsStyle),
            _buildStatsDivider(theme),
            Text('UTF-8', style: statsStyle),
            _buildStatsDivider(theme),
            Text(isMono ? 'Mono' : 'Prop', style: statsStyle),
            _buildStatsDivider(theme),
            Text(isWrap ? 'Wrap' : 'No Wrap', style: statsStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsDivider(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        '|',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10,
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}
