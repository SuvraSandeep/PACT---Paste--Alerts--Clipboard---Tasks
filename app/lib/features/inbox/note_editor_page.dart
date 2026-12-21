import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import 'note_organizer_sheet.dart';
import '../../settings/appearance_settings.dart';
import 'note_diff_page.dart';
import 'note_markdown_preview.dart';
import 'note_text_tools.dart';
import 'note_title.dart';
import 'txt_file_service.dart';

/// A specialized TextEditingController that supports live normal & regex search
/// match counting and color-coded highlight rendering via [buildTextSpan].
class NoteEditingController extends TextEditingController {
  NoteEditingController({super.text});

  String _searchQuery = '';
  String _replaceQuery = '';
  bool _matchCase = false;
  bool _useRegex = false;
  String? _regexError;
  int _currentMatchIndex = -1;
  final List<TextRange> _matches = [];

  String get searchQuery => _searchQuery;
  String get replaceQuery => _replaceQuery;
  bool get matchCase => _matchCase;
  bool get useRegex => _useRegex;
  String? get regexError => _regexError;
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

  void setUseRegex(bool value) {
    if (_useRegex == value) return;
    _useRegex = value;
    _updateMatches();
  }

  void clearSearch() {
    _searchQuery = '';
    _replaceQuery = '';
    _regexError = null;
    _currentMatchIndex = -1;
    _matches.clear();
    notifyListeners();
  }

  void _updateMatches() {
    _matches.clear();
    _regexError = null;
    if (_searchQuery.isEmpty) {
      _currentMatchIndex = -1;
      notifyListeners();
      return;
    }

    final content = text;
    if (_useRegex) {
      try {
        final regex = RegExp(
          _searchQuery,
          caseSensitive: _matchCase,
          multiLine: true,
        );
        for (final match in regex.allMatches(content)) {
          if (match.end > match.start) {
            _matches.add(TextRange(start: match.start, end: match.end));
          }
        }
      } on FormatException {
        _regexError = 'Invalid regex';
        _currentMatchIndex = -1;
        notifyListeners();
        return;
      }
    } else {
      final query = _matchCase ? _searchQuery : _searchQuery.toLowerCase();
      final source = _matchCase ? content : content.toLowerCase();

      var start = 0;
      while (start < source.length) {
        final index = source.indexOf(query, start);
        if (index == -1) break;
        _matches.add(TextRange(start: index, end: index + query.length));
        start = index + (query.isEmpty ? 1 : query.length);
      }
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

  String _expandRegexReplacement(Match match, String template) {
    return template.replaceAllMapped(RegExp(r'\$(\d+)'), (groupRef) {
      final index = int.tryParse(groupRef.group(1)!) ?? -1;
      if (index < 0 || index > match.groupCount) {
        return groupRef.group(0)!;
      }
      return match.group(index) ?? '';
    });
  }

  bool replaceCurrent() {
    if (_currentMatchIndex < 0 || _currentMatchIndex >= _matches.length) {
      return false;
    }
    final match = _matches[_currentMatchIndex];
    final current = text;
    var replacement = _replaceQuery;
    if (_useRegex) {
      try {
        final regex = RegExp(
          _searchQuery,
          caseSensitive: _matchCase,
          multiLine: true,
        );
        final slice = current.substring(match.start, match.end);
        final rxMatch = regex.firstMatch(slice);
        if (rxMatch != null) {
          replacement = _expandRegexReplacement(rxMatch, _replaceQuery);
        }
      } on FormatException {
        return false;
      }
    }

    final newText = current.replaceRange(match.start, match.end, replacement);
    final nextOffset = match.start + replacement.length;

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
    if (_useRegex) {
      try {
        final regex = RegExp(
          _searchQuery,
          caseSensitive: _matchCase,
          multiLine: true,
        );
        text = text.replaceAllMapped(regex, (m) {
          if (m.end <= m.start) return m.group(0) ?? '';
          return _expandRegexReplacement(m, _replaceQuery);
        });
      } on FormatException {
        return 0;
      }
    } else if (_matchCase) {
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

class TodoLineEntry {
  TodoLineEntry({required this.done, required this.text});
  bool done;
  String text;
}

final RegExp _todoLinePattern = RegExp(
  r'^(\s*(?:[-*]\s+)?)\[([ xX])\](?:\s+(.*))?$',
);

/// Returns true when a stored item uses checklist/to-do line markers.
bool isTodoNoteBody(String body) {
  for (final rawLine in body.split('\n')) {
    final trimmed = rawLine.trimLeft();
    if (_todoLinePattern.hasMatch(trimmed)) {
      return true;
    }
  }
  return false;
}

/// Parses every line in [body] into interactive checkable entries. Plain text
/// lines automatically become unchecked entries so any line can be marked done.
List<TodoLineEntry> parseTodoLines(String body) {
  if (body.isEmpty) return <TodoLineEntry>[];
  final result = <TodoLineEntry>[];
  for (final rawLine in body.split('\n')) {
    final trimmedLeft = rawLine.trimLeft();
    final match = _todoLinePattern.firstMatch(trimmedLeft);
    if (match != null) {
      final done = (match.group(2) ?? '').toLowerCase() == 'x';
      final text = (match.group(3) ?? '').trimRight();
      result.add(TodoLineEntry(done: done, text: text));
    } else {
      result.add(TodoLineEntry(done: false, text: rawLine.trimRight()));
    }
  }
  return result;
}

/// Serializes [entries] using canonical `[ ] ` / `[x] ` lines.
String serializeTodoLines(List<TodoLineEntry> entries) {
  final formatted = <String>[];
  for (final entry in entries) {
    final clean = entry.text.trim();
    if (clean.isEmpty) continue;
    formatted.add('${entry.done ? '[x]' : '[ ]'} $clean');
  }
  return formatted.join('\n');
}

/// Ensures every non-empty line in a To-Do body uses `[ ] ` / `[x] ` markers.
String normalizeTodoBody(String rawBody) {
  final entries = parseTodoLines(rawBody);
  final nonEmpty = entries.where((e) => e.text.trim().isNotEmpty).toList();
  if (nonEmpty.isEmpty) return '';
  return serializeTodoLines(nonEmpty);
}

class _TodoRowModel {
  _TodoRowModel({required this.done, String text = ''})
    : controller = TextEditingController(text: text),
      focusNode = FocusNode();

  bool done;
  final TextEditingController controller;
  final FocusNode focusNode;

  void dispose() {
    controller.dispose();
    focusNode.dispose();
  }
}

/// A full-window editor for Notes (plain/Markdown/code + Topic name) and To-Do
/// lists (interactive line-by-line checkoff).
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.repository,
    required this.appearance,
    required this.txtFiles,
    this.item,
    this.initialText,
    this.fileName,
    this.initialFolderId,
    this.initialTopicId,
    this.initialTopicName,
    this.isTodoMode = false,
  });

  final ItemStore repository;
  final LocalItem? item;
  final AppearanceController appearance;
  final TxtFileService txtFiles;
  final String? initialText;
  final String? fileName;
  final String? initialFolderId;
  final String? initialTopicId;
  final String? initialTopicName;
  final bool isTodoMode;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _EditorTab {
  _EditorTab({
    required this.id,
    this.item,
    this.fileName,
    this.topicName = '',
    this.savedTopicName = '',
    this.isTodoMode = false,
    required this.savedBody,
    required this.draftBody,
    TextSelection? selection,
  }) : selection = selection ?? const TextSelection.collapsed(offset: 0);

  final String id;
  LocalItem? item;
  String? fileName;
  String topicName;
  String savedTopicName;
  final bool isTodoMode;
  String savedBody;
  String draftBody;
  TextSelection selection;
  String? exportedText;

  bool get isDirty => item == null
      ? (draftBody.isNotEmpty && draftBody != exportedText) ||
            topicName.trim().isNotEmpty
      : draftBody != savedBody || topicName.trim() != savedTopicName.trim();

  String get displayTitle {
    final topic = topicName.trim();
    if (topic.isNotEmpty) {
      return topic.length > 24 ? '${topic.substring(0, 24)}…' : topic;
    }
    if (fileName != null && fileName!.trim().isNotEmpty) {
      return fileName!.trim();
    }
    if (item?.isConflictCopy == true) {
      return 'Recovered edit';
    }
    if (item != null) {
      return isTodoMode ? 'Untitled to-do' : 'Untitled note';
    }
    return isTodoMode ? 'New to-do' : 'New note';
  }
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late String _newFolderId =
      widget.initialFolderId ?? LocalItemRepository.inboxFolderId;
  late String? _newTopicId = widget.initialTopicId;
  late final NoteEditingController _body = NoteEditingController(
    text: widget.item?.body ?? widget.initialText ?? '',
  );
  late final TextEditingController _topicController = TextEditingController();
  late final FocusNode _titleFocusNode = FocusNode(debugLabel: 'note-name');
  Set<String> _photoTopicIds = const {};
  late final UndoHistoryController _undoController = UndoHistoryController();
  late final FocusNode _editorFocusNode = FocusNode(debugLabel: 'note-body');
  late final ScrollController _editorScrollController = ScrollController();
  late final ScrollController _gutterScrollController = ScrollController();
  final List<_EditorTab> _tabs = [];
  int _activeTabIndex = 0;
  int _nextTabSeq = 1;
  bool _anySavedInSession = false;
  bool _isPreviewMode = false;
  bool _rawTodoTextMode = false;
  bool _syncingTodoRows = false;
  final List<_TodoRowModel> _todoRows = <_TodoRowModel>[];
  List<PactCollection> _folders = const [];
  List<PactCollection> _topics = const [];

  bool _saving = false;
  bool _exporting = false;
  bool _attaching = false;
  bool _allowPop = false;
  String? _error;
  List<LocalPhoto> _attachedPhotos = const [];
  final List<({String name, Uint8List bytes})> _pendingAttachments = [];

  bool _showFindBar = false;
  bool _showReplace = false;
  late final TextEditingController _findController = TextEditingController();
  late final TextEditingController _replaceController = TextEditingController();
  late final FocusNode _findFocusNode = FocusNode();
  late final FocusNode _replaceFocusNode = FocusNode();

  _EditorTab get _activeTab => _tabs[_activeTabIndex];

  bool get _activeIsTodo => _tabs.isNotEmpty && _activeTab.isTodoMode;

  static String _stripTxtExtension(String name) {
    final trimmed = name.trim();
    if (trimmed.toLowerCase().endsWith('.txt') && trimmed.length > 4) {
      return trimmed.substring(0, trimmed.length - 4).trim();
    }
    return trimmed;
  }

  String _resolveTopicNameFromCollections(
    LocalItem? item,
    String? initialTopicId,
    List<PactCollection> topics,
  ) {
    final ids =
        item?.topicIds ??
        (initialTopicId == null ? const <String>[] : <String>[initialTopicId]);
    if (ids.isEmpty) return '';
    final names = <String>[];
    for (final id in ids) {
      for (final t in topics) {
        if (t.id == id && t.name.trim().isNotEmpty) {
          names.add(t.name.trim());
          break;
        }
      }
    }
    return names.join(' · ');
  }

  String _currentFolderName() {
    final targetId = _tabs.isNotEmpty && _activeTab.item != null
        ? _activeTab.item!.folderId
        : _newFolderId;
    for (final f in _folders) {
      if (f.id == targetId) return f.name;
    }
    if (targetId == LocalItemRepository.smartTagsFolderId) {
      return 'Smart Tags (NFC)';
    }
    return 'Inbox';
  }

  void _disposeTodoRows() {
    for (final row in _todoRows) {
      row.dispose();
    }
    _todoRows.clear();
  }

  void _rebuildTodoRowsFromBody(String bodyText) {
    _syncingTodoRows = true;
    try {
      _disposeTodoRows();
      final parsed = parseTodoLines(bodyText);
      if (parsed.isEmpty) {
        _todoRows.add(_TodoRowModel(done: false));
      } else {
        for (final entry in parsed) {
          _todoRows.add(_TodoRowModel(done: entry.done, text: entry.text));
        }
      }
    } finally {
      _syncingTodoRows = false;
    }
  }

  void _syncBodyFromTodoRows() {
    if (_syncingTodoRows) return;
    final entries = <TodoLineEntry>[
      for (final row in _todoRows)
        TodoLineEntry(done: row.done, text: row.controller.text),
    ];
    final nextBody = serializeTodoLines(entries);
    if (_body.text != nextBody) {
      _body.value = TextEditingValue(
        text: nextBody,
        selection: TextSelection.collapsed(offset: nextBody.length),
      );
    }
    _syncActiveTabState();
  }

  void _onTodoRowTextChanged(int index, String value) {
    if (value.contains('\n')) {
      final splitLines = value
          .replaceAll('\r\n', '\n')
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList();
      if (splitLines.isEmpty) {
        _todoRows[index].controller.text = '';
      } else {
        setState(() {
          _todoRows[index].controller.text = splitLines.first.trim();
          var insertAt = index + 1;
          for (var i = 1; i < splitLines.length; i++) {
            final parsed = parseTodoLines(splitLines[i]).first;
            _todoRows.insert(
              insertAt,
              _TodoRowModel(done: parsed.done, text: parsed.text),
            );
            insertAt++;
          }
        });
        _syncBodyFromTodoRows();
        return;
      }
    }
    _syncBodyFromTodoRows();
    if (mounted) setState(() {});
  }

  void _addTodoRow({int? afterIndex, bool requestFocus = true}) {
    final newRow = _TodoRowModel(done: false);
    final insertIndex = afterIndex == null ? _todoRows.length : afterIndex + 1;
    setState(() {
      _todoRows.insert(insertIndex.clamp(0, _todoRows.length), newRow);
    });
    _syncBodyFromTodoRows();
    if (requestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) newRow.focusNode.requestFocus();
      });
    }
  }

  void _removeTodoRow(int index) {
    if (index < 0 || index >= _todoRows.length) return;
    setState(() {
      final removed = _todoRows.removeAt(index);
      removed.dispose();
      if (_todoRows.isEmpty) {
        _todoRows.add(_TodoRowModel(done: false));
      }
    });
    _syncBodyFromTodoRows();
  }

  void _toggleFindBar() {
    setState(() {
      _showFindBar = !_showFindBar;
      if (!_showFindBar) {
        _body.clearSearch();
        _findController.clear();
        _replaceController.clear();
      } else {
        if (_isPreviewMode) _isPreviewMode = false;
        if (_activeIsTodo && !_rawTodoTextMode) {
          _syncBodyFromTodoRows();
          _rawTodoTextMode = true;
        }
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
    final initialBody = widget.item?.body ?? widget.initialText ?? '';
    final initialTopic = (widget.initialTopicName ?? '').trim().isNotEmpty
        ? widget.initialTopicName!.trim()
        : (widget.fileName != null && widget.fileName!.trim().isNotEmpty
              ? _stripTxtExtension(widget.fileName!)
              : '');
    final isTodo =
        widget.isTodoMode ||
        (widget.item != null && isTodoNoteBody(widget.item!.body));
    _topicController.text = initialTopic;
    _tabs.add(
      _EditorTab(
        id: 'tab-0',
        item: widget.item,
        fileName: widget.fileName,
        topicName: initialTopic,
        savedTopicName: widget.item == null ? '' : initialTopic,
        isTodoMode: isTodo,
        savedBody: widget.item?.body ?? '',
        draftBody: initialBody,
      ),
    );
    if (isTodo) {
      _rebuildTodoRowsFromBody(initialBody);
    }
    _topicController.addListener(_onTopicChanged);
    _body.addListener(_onBodyOrSelectionChanged);
    _editorScrollController.addListener(_syncGutterScroll);
    unawaited(_loadAttachments());
    unawaited(_loadCollectionMetadata());
  }

  void _onTopicChanged() {
    if (_tabs.isEmpty) return;
    _activeTab.topicName = _topicController.text;
    if (mounted) setState(() => _error = null);
  }

  /// The name a note gets when it is saved without one.
  String _suggestedTitle(_EditorTab tab, String body) =>
      defaultNoteTitle(tab.isTodoMode ? '' : body, todo: tab.isTodoMode);

  /// Enter in the title moves to the note, like a paper notebook.
  void _focusBody() {
    if (_activeIsTodo && !_rawTodoTextMode && _todoRows.isNotEmpty) {
      _todoRows.first.focusNode.requestFocus();
    } else {
      _editorFocusNode.requestFocus();
    }
  }

  /// A problem with the typed title that would stop Save, shown under the
  /// title while typing. [moveTo] is the folder that already owns the title.
  ({String message, PactCollection? moveTo})? _titleProblem() {
    if (_tabs.isEmpty || widget.repository is! LocalItemRepository) {
      return null;
    }
    final name = _topicController.text.trim();
    if (name.isEmpty || name == _activeTab.savedTopicName.trim()) return null;
    final folderId = _activeTab.item?.folderId ?? _newFolderId;
    for (final topic in _topics) {
      if (topic.name.trim().toLowerCase() != name.toLowerCase()) continue;
      if (_photoTopicIds.contains(topic.id)) {
        return (
          message: 'A photo already uses this name. Pick another title.',
          moveTo: null,
        );
      }
      final owner = topic.parentFolderId ?? LocalItemRepository.inboxFolderId;
      if (owner == folderId) return null;
      final folder = _folders.where((f) => f.id == owner).firstOrNull;
      return (
        message:
            '"${topic.name}" is already a title in ${folder?.name ?? 'another folder'}. Titles are unique, so pick another or save it there.',
        moveTo: folder,
      );
    }
    return null;
  }

  Future<void> _loadCollectionMetadata() async {
    final repo = widget.repository;
    if (repo is! LocalItemRepository) return;
    try {
      final folders = await repo.listCollections('folder');
      final topics = await repo.listCollections('topic');
      final photoTopicIds = await repo.photoNamedTopicIds();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _topics = topics;
        _photoTopicIds = photoTopicIds;
        for (final tab in _tabs) {
          final resolved = _resolveTopicNameFromCollections(
            tab.item,
            tab == _tabs.first ? _newTopicId : null,
            topics,
          );
          if (resolved.isNotEmpty && tab.savedTopicName.isEmpty) {
            final preserveUnsaved = tab.topicName != tab.savedTopicName;
            tab.savedTopicName = resolved;
            if (!preserveUnsaved || tab.topicName.isEmpty) {
              tab.topicName = resolved;
              if (tab == _activeTab) {
                _topicController.text = resolved;
              }
            }
            // A title-only note stores its title as the body. Show an empty
            // note under the title instead of the same words twice.
            if (tab.item != null &&
                !tab.isTodoMode &&
                tab.savedBody.trim() == resolved &&
                tab.draftBody == tab.savedBody) {
              tab.savedBody = '';
              tab.draftBody = '';
              if (tab == _activeTab) _body.text = '';
            }
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _loadAttachments() async {
    final repository = widget.repository;
    final item = _tabs.isEmpty ? null : _activeTab.item;
    if (repository is! LocalItemRepository || item == null) {
      if (mounted && _attachedPhotos.isNotEmpty) {
        setState(() => _attachedPhotos = const []);
      }
      return;
    }
    try {
      final list = await repository.photosForNote(item.id, allowLocked: true);
      if (mounted && _activeTab.item?.id == item.id) {
        setState(() => _attachedPhotos = list);
      }
    } catch (_) {}
  }

  Future<void> _pickAndAttachPhotos() async {
    if (_attaching || _saving) return;
    if (widget.repository is! LocalItemRepository) return;
    setState(() {
      _attaching = true;
      _error = null;
    });
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a photo',
        type: FileType.image,
      );
      if (file == null || !mounted) return;
      final repository = widget.repository as LocalItemRepository;
      final item = _activeTab.item;
      if (item != null) {
        await repository.importPhoto(
          file.name,
          file.readAsByteStream(),
          folderId: item.folderId,
          topicIds: item.topicIds,
          noteId: item.id,
        );
        _anySavedInSession = true;
        await _loadAttachments();
      } else {
        final collected = BytesBuilder(copy: false);
        await for (final chunk in file.readAsByteStream()) {
          collected.add(chunk);
        }
        final bytes = collected.takeBytes();
        if (bytes.isEmpty || !mounted) return;
        _pendingAttachments.add((name: file.name, bytes: bytes));
        _anySavedInSession = true;
        setState(() {});
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not attach photo: $error');
      }
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  Future<void> _removeAttachedPhoto(LocalPhoto photo) async {
    final repository = widget.repository;
    if (repository is! LocalItemRepository) return;
    try {
      await repository.detachPhotoFromNote(photo.id);
      _anySavedInSession = true;
      await _loadAttachments();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not remove photo attachment.');
      }
    }
  }

  void _showAttachmentPreview({
    String? filePath,
    Uint8List? bytes,
    required String title,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBar(
              title: Text(title, overflow: TextOverflow.ellipsis),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420, maxWidth: 480),
              child: InteractiveViewer(
                child: filePath != null
                    ? Image.file(
                        File(filePath),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text('Photo preview unavailable.'),
                          ),
                        ),
                      )
                    : Image.memory(
                        bytes ?? Uint8List(0),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text('Photo preview unavailable.'),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The note's name, written at the top of the note like a Google Keep
  /// title. The name is also the note's topic. Left blank, it shows the
  /// automatic name the note will get, which can be changed by typing.
  Widget _buildTitleField(ThemeData theme) {
    final problem = _titleProblem();
    final isLocal = widget.repository is LocalItemRepository;
    final typed = _topicController.text.trim();
    final hasContent = _activeIsTodo || _body.text.trim().isNotEmpty;
    final suggested = isLocal && typed.isEmpty && hasContent
        ? _suggestedTitle(_activeTab, _body.text)
        : null;
    final helper = problem != null
        ? null
        : suggested != null
        ? 'Automatic name. Type to change it.'
        : typed.isEmpty
        ? (_activeIsTodo
              ? 'Name this list. The name is also its topic.'
              : 'Name this note. The name is also its topic.')
        : null;
    final line = theme.colorScheme.outlineVariant.withValues(alpha: 0.45);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        key: const Key('note-editor-topic-name'),
        controller: _topicController,
        focusNode: _titleFocusNode,
        autofocus: widget.item == null,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.sentences,
        maxLength: 60,
        maxLines: 1,
        onSubmitted: (_) => _focusBody(),
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        decoration: InputDecoration(
          labelText: _activeIsTodo ? 'List name' : 'Note name',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: suggested ?? (_activeIsTodo ? 'Shopping list' : 'Title'),
          helperText: helper,
          errorText: problem?.message,
          errorMaxLines: 3,
          helperMaxLines: 2,
          filled: false,
          isDense: true,
          counterText: '',
          prefixIcon: const Icon(Icons.drive_file_rename_outline, size: 20),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 40,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          border: UnderlineInputBorder(borderSide: BorderSide(color: line)),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: line),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: theme.colorScheme.primary, width: 2),
          ),
        ),
      ),
    );
  }

  /// Where the note is saved, plus quick ways to fix or reuse a name.
  Widget _buildTopicHeaderBar(ThemeData theme) {
    if (widget.repository is! LocalItemRepository) {
      return const SizedBox.shrink();
    }
    final activeFolderId = _activeTab.item?.folderId ?? _newFolderId;
    final folderTopics = _topics
        .where(
          (t) =>
              (t.parentFolderId ?? LocalItemRepository.inboxFolderId) ==
                  activeFolderId &&
              !_photoTopicIds.contains(t.id),
        )
        .toList(growable: false);
    final moveTo = _titleProblem()?.moveTo;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ActionChip(
            key: const Key('note-editor-folder-chip'),
            avatar: const Icon(Icons.folder_outlined, size: 16),
            label: Text(_currentFolderName()),
            tooltip: _activeTab.item == null
                ? 'Choose the folder for this note'
                : 'Change folder and topics',
            onPressed: _activeTab.item == null
                ? _chooseNewFolder
                : _organizeActive,
          ),
          if (moveTo != null && _activeTab.item == null)
            TextButton.icon(
              key: const Key('note-editor-use-title-folder'),
              onPressed: () => setState(() {
                _newFolderId = moveTo.id;
                _newTopicId = null;
              }),
              icon: const Icon(Icons.drive_file_move_outline, size: 18),
              label: Text('Save in ${moveTo.name}'),
            ),
          if (folderTopics.isNotEmpty)
            PopupMenuButton<String>(
              key: const Key('note-editor-pick-topic'),
              tooltip: 'Use a name that already exists in this folder',
              onSelected: (name) {
                _topicController.text = name;
                _focusBody();
              },
              itemBuilder: (_) => [
                for (final topic in folderTopics)
                  PopupMenuItem<String>(
                    value: topic.name,
                    child: Text(topic.name),
                  ),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tag, size: 18),
                    SizedBox(width: 4),
                    Text('Existing names'),
                    Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInteractiveTodoEditor(ThemeData theme) {
    final doneCount = _todoRows
        .where((r) => r.done && r.controller.text.trim().isNotEmpty)
        .length;
    final totalCount = _todoRows
        .where((r) => r.controller.text.trim().isNotEmpty)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.checklist, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                '$doneCount of $totalCount done',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF34D399),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                key: const Key('todo-add-line'),
                onPressed: () => _addTodoRow(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add line'),
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                key: const Key('todo-raw-toggle'),
                onPressed: () {
                  _syncBodyFromTodoRows();
                  setState(() => _rawTodoTextMode = true);
                },
                icon: const Icon(Icons.notes, size: 15),
                label: const Text('Text mode'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
            itemCount: _todoRows.length + 1,
            itemBuilder: (context, index) {
              if (index == _todoRows.length) {
                return Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    key: const Key('todo-add-line-footer'),
                    leading: Icon(
                      Icons.add_circle_outline,
                      color: theme.colorScheme.primary,
                    ),
                    title: Text(
                      'Add to-do item…',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () => _addTodoRow(),
                  ),
                );
              }
              final row = _todoRows[index];
              return Padding(
                key: Key('todo-row-$index'),
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Checkbox(
                      key: Key('todo-line-check-$index'),
                      value: row.done,
                      onChanged: (checked) {
                        setState(() => row.done = checked ?? false);
                        _syncBodyFromTodoRows();
                      },
                    ),
                    Expanded(
                      child: TextField(
                        key: Key('todo-line-text-$index'),
                        controller: row.controller,
                        focusNode: row.focusNode,
                        autofocus: false,
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => _addTodoRow(afterIndex: index),
                        onChanged: (val) => _onTodoRowTextChanged(index, val),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          decoration: row.done
                              ? TextDecoration.lineThrough
                              : null,
                          color: row.done
                              ? theme.colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.65,
                                )
                              : null,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Write item (tap box to mark done)…',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: Key('todo-line-remove-$index'),
                      tooltip: 'Remove line',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.65,
                        ),
                      ),
                      onPressed: () => _removeTodoRow(index),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAttachmentStrip(ThemeData theme) {
    if (_attachedPhotos.isEmpty && _pendingAttachments.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      key: const Key('note-editor-attachments'),
      height: 76,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final photo in _attachedPhotos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _AttachmentThumbCard(
                key: Key('note-attachment-${photo.id}'),
                filePath: photo.filePath,
                label: photo.name,
                onTap: () => _showAttachmentPreview(
                  filePath: photo.filePath,
                  title: photo.name,
                ),
                onRemove: () => _removeAttachedPhoto(photo),
              ),
            ),
          for (var i = 0; i < _pendingAttachments.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _AttachmentThumbCard(
                key: Key('note-pending-attachment-$i'),
                bytes: _pendingAttachments[i].bytes,
                label: _pendingAttachments[i].name,
                onTap: () => _showAttachmentPreview(
                  bytes: _pendingAttachments[i].bytes,
                  title: _pendingAttachments[i].name,
                ),
                onRemove: () {
                  setState(() => _pendingAttachments.removeAt(i));
                },
              ),
            ),
        ],
      ),
    );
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

  void _syncActiveTabState() {
    if (_tabs.isEmpty) return;
    _activeTab.draftBody = _body.text;
    _activeTab.selection = _body.selection;
  }

  void _onBodyOrSelectionChanged() {
    _syncActiveTabState();
    if (mounted) setState(() {});
  }

  bool get _dirty {
    _syncActiveTabState();
    return _tabs.any((tab) => tab.isDirty) || _pendingAttachments.isNotEmpty;
  }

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
          content: Text(
            _tabs.length > 1
                ? 'One or more open note tabs have unsaved changes.'
                : 'This note has not been saved.',
          ),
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
    _closeWithResult(_anySavedInSession);
  }

  Future<List<String>> _resolveTopicIdsForSave(
    LocalItemRepository repo,
    String folderId,
    String topicName, {
    List<String> existingTopicIds = const [],
    String? previousTopicName,
  }) async {
    final clean = topicName.trim();
    if (clean.isEmpty) {
      if ((previousTopicName ?? '').trim().isNotEmpty &&
          existingTopicIds.length <= 1) {
        return const [];
      }
      return existingTopicIds;
    }
    // Topic names are unique across all folders.
    final allTopics = await repo.listCollections('topic');
    PactCollection? match;
    for (final topic in allTopics) {
      if (topic.name.trim().toLowerCase() == clean.toLowerCase()) {
        match = topic;
        break;
      }
    }
    if (match != null &&
        (match.parentFolderId ?? LocalItemRepository.inboxFolderId) !=
            folderId) {
      throw _TopicNameConflict(
        'The topic "${match.name}" already exists in another folder. Topic names are unique, so pick a different name or move the note to that folder.',
      );
    }
    if (match != null && (await repo.photoNamedTopicIds()).contains(match.id)) {
      throw _TopicNameConflict(
        'The topic "${match.name}" is the name of a photo. Pick a different topic for this note.',
      );
    }
    match ??= await repo.createCollection(
      'topic',
      clean,
      parentFolderId: folderId,
    );
    final updated = <String>[match.id];
    for (final id in existingTopicIds.skip(1)) {
      if (id != match.id && updated.length < 20) {
        updated.add(id);
      }
    }
    return updated;
  }

  Future<void> _save() async {
    if (_saving || _exporting) return;
    if (_activeIsTodo && !_rawTodoTextMode) {
      _syncBodyFromTodoRows();
    }
    _syncActiveTabState();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final tab = _activeTab;
      final item = tab.item;
      var topicText = _topicController.text.trim();
      tab.topicName = topicText;
      var effectiveBody = _body.text;
      // A title-only note keeps an empty note box on screen.
      final titleOnly =
          !tab.isTodoMode &&
          _body.text.trim().isEmpty &&
          topicText.isNotEmpty &&
          _pendingAttachments.isEmpty;
      if (tab.isTodoMode) {
        effectiveBody = normalizeTodoBody(effectiveBody);
      } else if (effectiveBody.trim().isEmpty && topicText.isNotEmpty) {
        // A title-only note, like Keep. The title is kept as the body too.
        effectiveBody = topicText;
      } else if (effectiveBody.trim().isEmpty &&
          _pendingAttachments.isNotEmpty) {
        effectiveBody = 'Photo note (${_pendingAttachments.first.name})';
      }
      // Check before any topic is created, so a failed save leaves nothing
      // behind.
      if (effectiveBody.trim().isEmpty) {
        setState(
          () => _error = tab.isTodoMode
              ? 'Add at least one item to this list before saving.'
              : 'Write a title or a note before saving.',
        );
        return;
      }
      if (effectiveBody.trim().length > LocalItemRepository.maxBodyLength) {
        setState(
          () => _error =
              'This note is too long. Keep it under ${LocalItemRepository.maxBodyLength} characters.',
        );
        return;
      }
      // Every note has a name. A blank name becomes the suggested one shown
      // in the name field, made unique so it never joins another note.
      if (topicText.isEmpty &&
          widget.repository is LocalItemRepository &&
          !(item == null && _newTopicId != null)) {
        final repo = widget.repository as LocalItemRepository;
        topicText = await repo.availableTopicName(
          _suggestedTitle(tab, effectiveBody),
        );
        tab.topicName = topicText;
        _topicController.text = topicText;
      }

      if (item == null) {
        LocalItem created;
        if (widget.repository is LocalItemRepository) {
          final repo = widget.repository as LocalItemRepository;
          final resolvedTopics = topicText.isNotEmpty
              ? await _resolveTopicIdsForSave(repo, _newFolderId, topicText)
              : (_newTopicId == null
                    ? const <String>[]
                    : <String>[_newTopicId!]);
          created = await repo.createTextInFolder(
            effectiveBody,
            _newFolderId,
            topicIds: resolvedTopics,
          );
          await _loadCollectionMetadata();
        } else {
          created = await widget.repository.createText(effectiveBody);
        }
        tab.item = created;
        tab.savedBody = titleOnly ? '' : effectiveBody;
        tab.savedTopicName = topicText;
        if (!titleOnly && _body.text != effectiveBody) {
          _body.text = effectiveBody;
        }
        _anySavedInSession = true;
        if (widget.repository is LocalItemRepository &&
            _pendingAttachments.isNotEmpty) {
          final repo = widget.repository as LocalItemRepository;
          for (final pending in _pendingAttachments) {
            await repo.importPhoto(
              pending.name,
              Stream<List<int>>.value(pending.bytes),
              folderId: created.folderId,
              topicIds: created.topicIds,
              noteId: created.id,
            );
          }
          _pendingAttachments.clear();
          await _loadAttachments();
        }
      } else if (tab.isDirty) {
        final bodyChanged =
            effectiveBody != (titleOnly ? item.body : tab.savedBody);
        if (bodyChanged) {
          await widget.repository.updateText(item.id, effectiveBody);
        }
        var nextTopicIds = item.topicIds;
        final topicChanged = topicText != tab.savedTopicName.trim();
        if (topicChanged && widget.repository is LocalItemRepository) {
          final repo = widget.repository as LocalItemRepository;
          nextTopicIds = await _resolveTopicIdsForSave(
            repo,
            item.folderId,
            topicText,
            existingTopicIds: item.topicIds,
            previousTopicName: tab.savedTopicName,
          );
          await repo.setItemTopics(item.id, nextTopicIds);
          await _loadCollectionMetadata();
        }
        tab.item = LocalItem(
          id: item.id,
          body: effectiveBody,
          createdAt: item.createdAt,
          isPinned: item.isPinned,
          folderId: item.folderId,
          topicIds: nextTopicIds,
        );
        tab.savedBody = titleOnly ? '' : effectiveBody;
        tab.savedTopicName = topicText;
        if (!titleOnly && _body.text != effectiveBody) {
          _body.text = effectiveBody;
        }
        _anySavedInSession = true;
      }
      if (!mounted) return;
      if (_tabs.length == 1) {
        _closeWithResult(true);
      } else {
        setState(() {});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Saved "${tab.displayTitle}".')));
      }
    } on ArgumentError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } on _TopicNameConflict catch (error) {
      if (mounted) {
        setState(
          () => _error = '${error.message} Your changes are still here.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save. Your changes are still here.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseNewFolder() async {
    final repository = widget.repository;
    if (repository is! LocalItemRepository) return;
    final folders = await repository.listCollections('folder');
    if (!mounted) return;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Save in folder'),
        children: [
          for (final folder in folders)
            SimpleDialogOption(
              key: Key('editor-folder-${folder.id}'),
              onPressed: () => Navigator.pop(dialogContext, folder.id),
              child: Text(folder.name),
            ),
        ],
      ),
    );
    if (chosen != null && mounted && chosen != _newFolderId) {
      setState(() {
        _newFolderId = chosen;
        _newTopicId = null;
      });
    }
  }

  Future<void> _organizeActive() async {
    final repository = widget.repository;
    final item = _activeTab.item;
    if (repository is! LocalItemRepository || item == null) return;
    final typedTitle = _topicController.text;
    final titleWasEdited =
        typedTitle.trim() != _activeTab.savedTopicName.trim();
    final changed = await showNoteOrganizer(context, repository, item);
    if (!changed || !mounted) return;
    final updated = await repository.activeTextNote(item.id);
    if (updated != null && mounted) {
      _activeTab.item = updated;
      await _loadCollectionMetadata();
      final refreshedName = _resolveTopicNameFromCollections(
        updated,
        null,
        _topics,
      );
      if (mounted) {
        setState(() {
          _activeTab.savedTopicName = refreshedName;
          // Keep a title the person typed but has not saved yet.
          final shown = titleWasEdited ? typedTitle : refreshedName;
          _activeTab.topicName = shown;
          _topicController.text = shown;
        });
      }
    }
  }

  Future<void> _exportTxt() async {
    if (_exporting || _saving) return;
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final topicName = _topicController.text.trim();
      final name = topicName.isNotEmpty
          ? topicName
          : (_activeTab.fileName?.trim().isNotEmpty == true
                ? _activeTab.fileName!.trim()
                : (_activeIsTodo ? 'PACT-todo.txt' : 'PACT-note.txt'));
      final exported = await widget.txtFiles.saveAs(name, _body.text);
      if (!mounted) return;
      if (exported) {
        setState(() => _activeTab.exportedText = _body.text);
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

  void _switchToTab(int index) {
    if (index < 0 || index >= _tabs.length || index == _activeTabIndex) return;
    if (_activeIsTodo && !_rawTodoTextMode) {
      _syncBodyFromTodoRows();
    }
    _syncActiveTabState();
    setState(() {
      _activeTabIndex = index;
      _error = null;
      _attachedPhotos = const [];
      _topicController.text = _activeTab.topicName;
      _body.value = TextEditingValue(
        text: _activeTab.draftBody,
        selection: _activeTab.selection,
      );
      if (_activeTab.isTodoMode) {
        _rawTodoTextMode = false;
        _rebuildTodoRowsFromBody(_activeTab.draftBody);
      }
    });
    unawaited(_loadAttachments());
  }

  void _openBlankTab() {
    if (_activeIsTodo && !_rawTodoTextMode) {
      _syncBodyFromTodoRows();
    }
    _syncActiveTabState();
    setState(() {
      _tabs.add(
        _EditorTab(
          id: 'tab-${_nextTabSeq++}',
          isTodoMode: widget.isTodoMode,
          savedBody: '',
          draftBody: '',
        ),
      );
      _activeTabIndex = _tabs.length - 1;
      _error = null;
      _isPreviewMode = false;
      _attachedPhotos = const [];
      _topicController.clear();
      _body.value = const TextEditingValue();
      if (widget.isTodoMode) {
        _rawTodoTextMode = false;
        _rebuildTodoRowsFromBody('');
      }
    });
  }

  void _openExistingItemTab(LocalItem item) {
    final existingIndex = _tabs.indexWhere((tab) => tab.item?.id == item.id);
    if (existingIndex != -1) {
      _switchToTab(existingIndex);
      return;
    }
    if (_activeIsTodo && !_rawTodoTextMode) {
      _syncBodyFromTodoRows();
    }
    _syncActiveTabState();
    final topicName = _resolveTopicNameFromCollections(item, null, _topics);
    final isTodo = widget.isTodoMode || isTodoNoteBody(item.body);
    setState(() {
      _tabs.add(
        _EditorTab(
          id: 'tab-${_nextTabSeq++}',
          item: item,
          topicName: topicName,
          savedTopicName: topicName,
          isTodoMode: isTodo,
          savedBody: item.body,
          draftBody: item.body,
        ),
      );
      _activeTabIndex = _tabs.length - 1;
      _error = null;
      _attachedPhotos = const [];
      _topicController.text = topicName;
      _body.value = TextEditingValue(text: item.body);
      if (isTodo) {
        _rawTodoTextMode = false;
        _rebuildTodoRowsFromBody(item.body);
      }
    });
    unawaited(_loadAttachments());
  }

  Future<void> _showOpenTabPicker() async {
    List<LocalItem> notes;
    try {
      notes = await widget.repository.listItems();
    } catch (_) {
      notes = const [];
    }
    if (!mounted) return;

    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            ListTile(
              key: const Key('tab-picker-new-blank'),
              leading: const Icon(Icons.note_add_outlined),
              title: Text(
                widget.isTodoMode
                    ? 'New blank to-do tab'
                    : 'New blank note tab',
              ),
              subtitle: const Text('Start another draft alongside this item'),
              onTap: () => Navigator.pop(sheetContext, '__new__'),
            ),
            if (notes.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Text(
                  'Open saved item in tab',
                  style: Theme.of(sheetContext).textTheme.labelMedium,
                ),
              ),
              for (final note in notes.where(
                (n) => widget.isTodoMode == isTodoNoteBody(n.body),
              ))
                ListTile(
                  key: Key('tab-picker-note-${note.id}'),
                  leading: Icon(
                    _tabs.any((t) => t.item?.id == note.id)
                        ? Icons.tab
                        : Icons.description_outlined,
                  ),
                  title: Text(
                    () {
                      final resolved = _resolveTopicNameFromCollections(
                        note,
                        null,
                        _topics,
                      );
                      if (resolved.isNotEmpty) return resolved;
                      return isTodoNoteBody(note.body)
                          ? 'Untitled to-do'
                          : 'Untitled note';
                    }(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _tabs.any((t) => t.item?.id == note.id)
                      ? const Text('Open')
                      : null,
                  onTap: () => Navigator.pop(sheetContext, note.id),
                ),
            ],
          ],
        ),
      ),
    );

    if (!mounted || selected == null) return;
    if (selected == '__new__') {
      _openBlankTab();
      return;
    }
    final match = notes.where((n) => n.id == selected).firstOrNull;
    if (match != null) {
      _openExistingItemTab(match);
    }
  }

  Future<void> _closeTab(int index) async {
    if (_tabs.length <= 1) {
      await _requestClose();
      return;
    }
    if (_activeIsTodo && !_rawTodoTextMode) {
      _syncBodyFromTodoRows();
    }
    _syncActiveTabState();
    final target = _tabs[index];
    if (target.isDirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard tab changes?'),
          content: Text('"${target.displayTitle}" has unsaved edits.'),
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

    setState(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      } else if (_activeTabIndex > index) {
        _activeTabIndex -= 1;
      }
      _error = null;
      _topicController.text = _activeTab.topicName;
      _body.value = TextEditingValue(
        text: _activeTab.draftBody,
        selection: _activeTab.selection,
      );
      if (_activeTab.isTodoMode) {
        _rawTodoTextMode = false;
        _rebuildTodoRowsFromBody(_activeTab.draftBody);
      }
    });
  }

  void _toggleMarkdownTaskLine(int lineIndex) {
    final lines = _body.text.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return;
    final line = lines[lineIndex];
    final unchecked = RegExp(r'^(\s*[-*]\s+)\[ \](.*)$');
    final checked = RegExp(r'^(\s*[-*]\s+)\[[xX]\](.*)$');
    String? updated;
    if (unchecked.hasMatch(line)) {
      updated = line.replaceFirstMapped(
        unchecked,
        (m) => '${m.group(1)}[x]${m.group(2)}',
      );
    } else if (checked.hasMatch(line)) {
      updated = line.replaceFirstMapped(
        checked,
        (m) => '${m.group(1)}[ ]${m.group(2)}',
      );
    }
    if (updated == null) return;
    lines[lineIndex] = updated;
    final nextText = lines.join('\n');
    _body.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(
        offset: _body.selection.baseOffset.clamp(0, nextText.length),
      ),
    );
  }

  Future<void> _openCompareDiff() async {
    _syncActiveTabState();
    List<LocalItem> candidates;
    try {
      candidates = await widget.repository.listItems();
    } catch (_) {
      candidates = const [];
    }
    if (!mounted) return;
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => NoteDiffPage(
          currentTitle: _activeTab.displayTitle,
          currentBody: _body.text,
          candidates: candidates,
          currentItemId: _activeTab.item?.id,
        ),
      ),
    );
    if (!mounted || result == null) return;
    _body.value = TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Updated note from comparison view.')),
    );
  }

  Future<void> _runToolAction(String action) async {
    switch (action) {
      case 'case_upper':
        _body.value = NoteTextTools.transformCase(
          _body.value,
          (s) => s.toUpperCase(),
        );
        break;
      case 'case_lower':
        _body.value = NoteTextTools.transformCase(
          _body.value,
          (s) => s.toLowerCase(),
        );
        break;
      case 'case_title':
        _body.value = NoteTextTools.transformCase(
          _body.value,
          NoteTextTools.toTitleCase,
        );
        break;
      case 'case_snake':
        _body.value = NoteTextTools.transformCase(
          _body.value,
          NoteTextTools.toSnakeCase,
        );
        break;
      case 'line_duplicate':
        _body.value = NoteTextTools.duplicateLine(_body.value);
        break;
      case 'line_delete':
        _body.value = NoteTextTools.deleteLine(_body.value);
        break;
      case 'line_up':
        _body.value = NoteTextTools.moveLineUp(_body.value);
        break;
      case 'line_down':
        _body.value = NoteTextTools.moveLineDown(_body.value);
        break;
      case 'sort_asc':
        _body.value = NoteTextTools.sortLines(_body.value, ascending: true);
        break;
      case 'sort_desc':
        _body.value = NoteTextTools.sortLines(_body.value, ascending: false);
        break;
      case 'remove_blank':
        _body.value = NoteTextTools.removeBlankLines(_body.value);
        break;
      case 'compare':
        await _openCompareDiff();
        return;
      case 'open_tab':
        await _showOpenTabPicker();
        return;
      case 'new_tab':
        _openBlankTab();
        return;
      default:
        return;
    }
    if (!_isPreviewMode) {
      _editorFocusNode.requestFocus();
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
    _topicController.removeListener(_onTopicChanged);
    _topicController.dispose();
    _titleFocusNode.dispose();
    _disposeTodoRows();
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
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
              unawaited(_save()),
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
              unawaited(_save()),
        },
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: _activeIsTodo ? 'Back to to-do' : 'Back to notes',
              icon: const Icon(Icons.arrow_back),
              onPressed: _requestClose,
            ),
            title: Text(
              (_activeTab.fileName != null &&
                      (_activeTab.topicName.trim().isEmpty ||
                          _activeTab.topicName.trim() ==
                              _stripTxtExtension(_activeTab.fileName!)))
                  ? _activeTab.fileName!
                  : (_activeTab.topicName.trim().isNotEmpty
                        ? _activeTab.topicName.trim()
                        : (_activeTab.item?.isConflictCopy == true
                              ? 'Review recovered edit'
                              : _activeTab.item == null
                              ? (_activeIsTodo ? 'New to-do' : 'New note')
                              : (_activeIsTodo ? 'Edit to-do' : 'Edit note'))),
            ),
            actions: [
              if (widget.repository is LocalItemRepository) ...[
                IconButton(
                  key: const Key('note-editor-attach-photo'),
                  tooltip: _attaching ? 'Attaching photo…' : 'Attach photo',
                  onPressed: _attaching || _saving
                      ? null
                      : _pickAndAttachPhotos,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
                IconButton(
                  key: const Key('note-editor-organize'),
                  tooltip: _activeTab.item == null
                      ? 'Choose folder'
                      : 'Folder & topics',
                  onPressed: _activeTab.item == null
                      ? _chooseNewFolder
                      : _organizeActive,
                  icon: const Icon(Icons.folder_outlined),
                ),
              ],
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
                    if (_tabs.length > 1) _buildTabStrip(theme),
                    _buildFindBar(theme),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_activeTab.item?.isConflictCopy == true)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'This copy preserves a competing edit. Compare it with the original note if present. You can keep, merge, or move this copy to Bin after review.',
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                    OutlinedButton.icon(
                                      key: const Key('conflict-compare-button'),
                                      onPressed: _openCompareDiff,
                                      icon: const Icon(
                                        Icons.compare_arrows,
                                        size: 18,
                                      ),
                                      label: const Text('Compare versions'),
                                    ),
                                  ],
                                ),
                              ),
                            _buildTopicHeaderBar(theme),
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
                                          widget
                                                  .appearance
                                                  .settings
                                                  .alignment ==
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
                                          widget
                                                  .appearance
                                                  .settings
                                                  .alignment ==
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
                                          widget
                                                  .appearance
                                                  .settings
                                                  .alignment ==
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
                                    key: const Key(
                                      'format-toggle-line-numbers',
                                    ),
                                    tooltip:
                                        widget
                                            .appearance
                                            .settings
                                            .showLineNumbers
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
                                  _buildFormatDivider(theme),
                                  IconButton(
                                    key: const Key(
                                      'format-toggle-markdown-preview',
                                    ),
                                    tooltip: _isPreviewMode
                                        ? 'Switch to plain-text editor'
                                        : 'Preview Markdown',
                                    onPressed: () => setState(
                                      () => _isPreviewMode = !_isPreviewMode,
                                    ),
                                    icon: Icon(
                                      _isPreviewMode
                                          ? Icons.edit_note
                                          : Icons.visibility_outlined,
                                      color: _isPreviewMode
                                          ? theme.colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                  _buildToolsMenu(theme),
                                  IconButton(
                                    key: const Key('note-editor-add-tab'),
                                    tooltip: 'Open another note tab',
                                    onPressed: _showOpenTabPicker,
                                    icon: const Icon(Icons.note_add_outlined),
                                  ),
                                  if (_activeIsTodo && _rawTodoTextMode) ...[
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      key: const Key('todo-checklist-toggle'),
                                      onPressed: () {
                                        setState(() {
                                          _rawTodoTextMode = false;
                                          _rebuildTodoRowsFromBody(_body.text);
                                        });
                                      },
                                      icon: const Icon(
                                        Icons.checklist,
                                        size: 16,
                                      ),
                                      label: const Text('Checklist view'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            _buildAttachmentStrip(theme),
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
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildTitleField(theme),
                                    Expanded(
                                      child:
                                          (_activeIsTodo &&
                                              !_rawTodoTextMode &&
                                              !_isPreviewMode)
                                          ? _buildInteractiveTodoEditor(theme)
                                          : IndexedStack(
                                              index: _isPreviewMode ? 1 : 0,
                                              children: [
                                                LayoutBuilder(
                                                  builder: (context, constraints) {
                                                    final isMono = widget
                                                        .appearance
                                                        .settings
                                                        .isMonospace;
                                                    final isWrap = widget
                                                        .appearance
                                                        .settings
                                                        .wordWrap;
                                                    final showGutter = widget
                                                        .appearance
                                                        .settings
                                                        .showLineNumbers;

                                                    final baseStyle =
                                                        theme
                                                            .textTheme
                                                            .bodyLarge ??
                                                        const TextStyle(
                                                          fontSize: 15,
                                                        );
                                                    final editorStyle =
                                                        baseStyle.copyWith(
                                                          fontFamily: isMono
                                                              ? 'monospace'
                                                              : null,
                                                          fontSize: 15,
                                                          height: 1.48,
                                                        );
                                                    final editorStrut =
                                                        StrutStyle.fromTextStyle(
                                                          editorStyle,
                                                          forceStrutHeight:
                                                              true,
                                                        );

                                                    final lines = _body.text
                                                        .split('\n');
                                                    final gutterWidth =
                                                        !showGutter
                                                        ? 0.0
                                                        : lines.length >= 1000
                                                        ? 50.0
                                                        : 40.0;
                                                    final viewportWidth =
                                                        (constraints.maxWidth -
                                                                gutterWidth)
                                                            .clamp(
                                                              120.0,
                                                              double.infinity,
                                                            );

                                                    var maxLen = 0;
                                                    for (final line in lines) {
                                                      if (line.length >
                                                          maxLen) {
                                                        maxLen = line.length;
                                                      }
                                                    }
                                                    final estimatedWidth =
                                                        (maxLen + 15) * 10.0;
                                                    final contentWidth =
                                                        estimatedWidth >
                                                            viewportWidth
                                                        ? estimatedWidth
                                                        : viewportWidth;
                                                    final wrapMaxWidth =
                                                        (viewportWidth - 24.0)
                                                            .clamp(
                                                              60.0,
                                                              double.infinity,
                                                            );

                                                    return Row(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        if (showGutter)
                                                          _buildGutter(
                                                            theme: theme,
                                                            lines: lines,
                                                            gutterWidth:
                                                                gutterWidth,
                                                            editorStyle:
                                                                editorStyle,
                                                            editorStrut:
                                                                editorStrut,
                                                            isWrap: isWrap,
                                                            wrapMaxWidth:
                                                                wrapMaxWidth,
                                                          ),
                                                        Expanded(
                                                          child: SingleChildScrollView(
                                                            scrollDirection:
                                                                Axis.horizontal,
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
                                                                controller:
                                                                    _body,
                                                                focusNode:
                                                                    _editorFocusNode,
                                                                scrollController:
                                                                    _editorScrollController,
                                                                undoController:
                                                                    _undoController,
                                                                autofocus:
                                                                    false,
                                                                expands: true,
                                                                minLines: null,
                                                                maxLines: null,
                                                                maxLength:
                                                                    LocalItemRepository
                                                                        .maxBodyLength,
                                                                textAlignVertical:
                                                                    TextAlignVertical
                                                                        .top,
                                                                textAlign: widget
                                                                    .appearance
                                                                    .settings
                                                                    .alignment
                                                                    .textAlign,
                                                                style:
                                                                    editorStyle,
                                                                strutStyle:
                                                                    editorStrut,
                                                                onChanged: (_) =>
                                                                    setState(
                                                                      () => _error =
                                                                          null,
                                                                    ),
                                                                decoration: const InputDecoration(
                                                                  filled: false,
                                                                  contentPadding:
                                                                      EdgeInsets.symmetric(
                                                                        horizontal:
                                                                            12,
                                                                        vertical:
                                                                            12,
                                                                      ),
                                                                  hintText: 'Write your note…',
                                                                  border:
                                                                      InputBorder
                                                                          .none,
                                                                  enabledBorder:
                                                                      InputBorder
                                                                          .none,
                                                                  focusedBorder:
                                                                      InputBorder
                                                                          .none,
                                                                  counterText:
                                                                      '',
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                                NoteMarkdownPreview(
                                                  key: const Key(
                                                    'note-markdown-preview',
                                                  ),
                                                  markdown: _body.text,
                                                  textAlign: widget
                                                      .appearance
                                                      .settings
                                                      .alignment
                                                      .textAlign,
                                                  onToggleTaskLine:
                                                      _toggleMarkdownTaskLine,
                                                ),
                                              ],
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!_isPreviewMode) _buildAccessoryBar(theme),
                    _buildStatsBar(theme),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabStrip(ThemeData theme) {
    return Container(
      key: const Key('note-editor-tab-strip'),
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final tab = _tabs[index];
                final active = index == _activeTabIndex;
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Material(
                    color: active
                        ? theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.75,
                          )
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      key: Key('editor-tab-$index'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _switchToTab(index),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tab.isDirty
                                  ? '• ${tab.displayTitle}'
                                  : tab.displayTitle,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: active
                                    ? theme.colorScheme.onPrimaryContainer
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              key: Key('editor-tab-close-$index'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => unawaited(_closeTab(index)),
                              child: Icon(
                                Icons.close,
                                size: 15,
                                color: active
                                    ? theme.colorScheme.onPrimaryContainer
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          IconButton(
            key: const Key('editor-tab-strip-add'),
            tooltip: 'Open another tab',
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: _showOpenTabPicker,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  Widget _buildToolsMenu(ThemeData theme) {
    return PopupMenuButton<String>(
      key: const Key('format-tools-menu'),
      tooltip: 'Text tools & compare',
      icon: const Icon(Icons.tune),
      onSelected: (value) => unawaited(_runToolAction(value)),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'case_upper',
          child: Text('UPPERCASE selection / line'),
        ),
        PopupMenuItem(
          value: 'case_lower',
          child: Text('lowercase selection / line'),
        ),
        PopupMenuItem(
          value: 'case_title',
          child: Text('Title Case selection / line'),
        ),
        PopupMenuItem(
          value: 'case_snake',
          child: Text('snake_case selection / line'),
        ),
        PopupMenuDivider(),
        PopupMenuItem(value: 'line_duplicate', child: Text('Duplicate line')),
        PopupMenuItem(value: 'line_delete', child: Text('Delete line')),
        PopupMenuItem(value: 'line_up', child: Text('Move line up')),
        PopupMenuItem(value: 'line_down', child: Text('Move line down')),
        PopupMenuItem(value: 'sort_asc', child: Text('Sort lines A → Z')),
        PopupMenuItem(value: 'sort_desc', child: Text('Sort lines Z → A')),
        PopupMenuItem(value: 'remove_blank', child: Text('Remove empty lines')),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'compare',
          child: Text('Compare with another note…'),
        ),
        PopupMenuItem(value: 'open_tab', child: Text('Open note in tab…')),
        PopupMenuItem(value: 'new_tab', child: Text('New blank tab')),
      ],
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
    final regexError = _body.regexError;
    final matchCountText =
        regexError ??
        (_body.searchQuery.isEmpty
            ? ''
            : matchCount == 0
            ? '0 of 0'
            : '${currentIdx + 1} of $matchCount');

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
                  decoration: InputDecoration(
                    hintText: _body.useRegex
                        ? 'Find with regex…'
                        : 'Find in note…',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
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
                      color: regexError != null || matchCount == 0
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
                key: const Key('find-regex-toggle'),
                tooltip: 'Use Regular Expression',
                icon: Text(
                  '.*',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _body.useRegex ? theme.colorScheme.primary : null,
                  ),
                ),
                onPressed: () {
                  _body.setUseRegex(!_body.useRegex);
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

class _AttachmentThumbCard extends StatelessWidget {
  const _AttachmentThumbCard({
    super.key,
    this.filePath,
    this.bytes,
    required this.label,
    required this.onTap,
    required this.onRemove,
  });

  final String? filePath;
  final Uint8List? bytes;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 152,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(9),
              ),
              child: filePath != null
                  ? Image.file(
                      File(filePath!),
                      width: 60,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 60,
                        height: 76,
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined),
                      ),
                    )
                  : Image.memory(
                      bytes ?? Uint8List(0),
                      width: 60,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 60,
                        height: 76,
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined),
                      ),
                    ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Remove attachment',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}

/// A topic name that cannot be used for this note.
class _TopicNameConflict implements Exception {
  const _TopicNameConflict(this.message);

  final String message;
}
