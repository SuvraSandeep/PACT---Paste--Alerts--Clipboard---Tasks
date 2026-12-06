import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

import '../../data/local_item_repository.dart';
import 'note_editor_page.dart';
import 'note_organizer_sheet.dart';
import 'txt_file_service.dart';
import '../../settings/appearance_settings.dart';

enum _NoteCategory { all, pinned, code, checklist }

enum _DetectedNoteType { conflict, code, checklist, text }

class InboxPanel extends StatefulWidget {
  const InboxPanel({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
    this.openDevices,
    this.openTasks,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;
  final VoidCallback? openDevices;
  final VoidCallback? openTasks;

  @override
  State<InboxPanel> createState() => _InboxPanelState();
}

class _InboxPanelState extends State<InboxPanel> {
  final _search = TextEditingController();
  final _peerSearch = TextEditingController();
  ItemStore? _repository;
  List<LocalItem> _items = const [];
  List<LocalPhoto> _photos = const [];
  List<PactCollection> _folders = const [];
  List<PactCollection> _topics = const [];
  String? _folderFilter;
  String? _topicFilter;
  PeerNoteSnapshot? _peerSnapshot;
  bool _showPeer = false;
  Timer? _searchTimer;
  int _loadGeneration = 0;
  bool _loading = true;
  bool _grid = false;
  bool _pasting = false;
  _NoteCategory _category = _NoteCategory.all;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final repository =
          await (widget.openRepository?.call() ??
              LocalItemRepository.openDefault());
      if (!mounted) {
        if (widget.openRepository == null) await repository.close();
        return;
      }
      _repository = repository;
      await _reload();
      await _refreshPeerSnapshot();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not open local storage. Check available space and retry.';
        });
      }
    }
  }

  Future<void> _refreshPeerSnapshot() async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    try {
      final snapshot = await repository.latestTrustedPeerSnapshot();
      if (mounted) setState(() => _peerSnapshot = snapshot);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not read the last verified peer view.');
      }
    }
  }

  void _selectDevice(bool peer) {
    setState(() => _showPeer = peer);
    if (peer) {
      unawaited(_refreshPeerSnapshot());
    } else {
      unawaited(_reload());
    }
  }

  Future<void> _reload() async {
    final repository = _repository;
    if (repository == null) return;
    final generation = ++_loadGeneration;
    setState(() => _loading = true);
    try {
      final items = repository is LocalItemRepository
          ? await repository.listCollectionItems(
              query: _search.text,
              folderId: _folderFilter,
              topicId: _topicFilter,
            )
          : await repository.listItems(query: _search.text);
      final photos = repository is LocalItemRepository
          ? await repository.listPhotos(
              query: _search.text,
              folderId: _folderFilter,
              topicId: _topicFilter,
            )
          : const <LocalPhoto>[];
      final folders = repository is LocalItemRepository
          ? await repository.listCollections('folder')
          : const <PactCollection>[];
      final topics = repository is LocalItemRepository
          ? await repository.listCollections('topic')
          : const <PactCollection>[];
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _items = items;
          _photos = photos;
          _folders = folders;
          _topics = topics;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _error = 'Could not read your local items. Try again.';
        });
      }
    }
  }

  void _queueSearch(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 180), () {
      unawaited(_reload());
    });
  }

  Future<void> _openEditor([
    LocalItem? item,
    TxtDocument? document,
    String? initialText,
  ]) async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          repository: repository,
          appearance: widget.appearance,
          txtFiles: widget.txtFiles ?? const NativeTxtFileService(),
          item: item,
          initialText: document?.body ?? initialText,
          fileName: document?.name,
          initialFolderId: item == null ? _folderFilter : null,
          initialTopicId: item == null ? _topicFilter : null,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Saved on this device')));
    await _reload();
  }

  Future<void> _openTxt() async {
    if (_repository == null) return;
    try {
      final document = await (widget.txtFiles ?? const NativeTxtFileService())
          .open();
      if (document != null && mounted) await _openEditor(null, document);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not open this .txt file. Your notes are unchanged.',
        );
      }
    }
  }

  Future<void> _openFiles() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Text file (.txt)'),
              subtitle: const Text('Open a copy as a note'),
              onTap: () => Navigator.pop(context, 'txt'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('Photo'),
              subtitle: const Text('JPEG, PNG or WebP · up to 25 MB'),
              onTap: () => Navigator.pop(context, 'photo'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'txt' && mounted) await _openTxt();
    if (choice == 'photo' && mounted) await _importPhoto();
  }

  Future<void> _importPhoto() async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a photo',
        type: FileType.image,
      );
      if (file == null) return;
      final result = await repository.importPhoto(
        file.name,
        file.readAsByteStream(),
        folderId: _folderFilter ?? LocalItemRepository.inboxFolderId,
        topicIds: _topicFilter == null ? const [] : [_topicFilter!],
      );
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.alreadyPresent
                ? 'This photo is already in PACT.'
                : 'Photo saved here. Tap Sync to send it to your own device.',
          ),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not import photo: $error');
    }
  }

  Future<void> _openPhoto(LocalPhoto photo) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(photo.name)),
          body: Center(
            child: InteractiveViewer(
              child: Image.file(
                File(photo.filePath),
                errorBuilder: (_, _, _) =>
                    const Text('Photo file is missing or damaged.'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deletePhoto(LocalPhoto photo) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    await repository.movePhotoToBin(photo.id);
    if (mounted) {
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Photo moved to this device’s Bin. The deletion syncs, but the Bin copy does not.',
            ),
          ),
        );
      }
    }
  }

  Widget _buildPhotoCard(LocalPhoto photo, double width) => SizedBox(
    width: width,
    child: Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _openPhoto(photo),
            child: SizedBox(
              width: double.infinity,
              height: _grid ? 150 : 110,
              child: Image.file(
                File(photo.filePath),
                fit: BoxFit.cover,
                cacheWidth: 700,
                errorBuilder: (_, _, _) =>
                    const Center(child: Text('Photo unavailable')),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.photo_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    photo.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Photo options',
                  onSelected: (value) {
                    if (value == 'delete') _deletePhoto(photo);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Move to Bin')),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _copy(LocalItem item) async {
    await Clipboard.setData(ClipboardData(text: item.body));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Copied note text')));
    }
  }

  Future<void> _organize(LocalItem item) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    final changed = await showNoteOrganizer(context, repository, item);
    if (changed && mounted) await _reload();
  }

  Future<String?> _askCollectionName(String label, {String? initial}) async {
    return askCollectionName(
      context,
      label,
      initial: initial,
      actionLabel: 'Save',
    );
  }

  Future<void> _createCollection(String kind) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    final name = await _askCollectionName(kind);
    if (name == null) return;
    try {
      final created = await repository.createCollection(kind, name);
      if (!mounted) return;
      setState(() {
        if (kind == 'folder') {
          _folderFilter = created.id;
          _topicFilter = null;
        } else {
          _topicFilter = created.id;
          _folderFilter = null;
        }
      });
      await _reload();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst(
            'Invalid argument(s): ',
            '',
          ),
        );
      }
    }
  }

  Future<void> _collectionActions(PactCollection collection) async {
    if (collection.id == LocalItemRepository.inboxFolderId) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(collection.name),
              subtitle: Text(collection.kind == 'folder' ? 'Folder' : 'Topic'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(sheetContext, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete'),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final repository = _repository as LocalItemRepository;
    try {
      if (action == 'rename') {
        final name = await _askCollectionName(
          collection.kind,
          initial: collection.name,
        );
        if (name == null) return;
        await repository.renameCollection(collection.id, name);
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text('Delete ${collection.name}?'),
            content: Text(
              collection.kind == 'folder'
                  ? 'Notes in this folder will move to Inbox. No notes will be deleted.'
                  : 'This topic will be removed from its notes. No notes will be deleted.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        await repository.deleteCollection(collection.id);
        if (_folderFilter == collection.id) _folderFilter = null;
        if (_topicFilter == collection.id) _topicFilter = null;
      }
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst(
            'Invalid argument(s): ',
            '',
          ),
        );
      }
    }
  }

  Future<void> _pin(LocalItem item) async {
    final repository = _repository;
    if (repository == null) return;
    try {
      await repository.setPinned(item.id, pinned: !item.isPinned);
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not update this item. Try again.');
      }
    }
  }

  Future<void> _createTaskFromItem(LocalItem item) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    final lines = item.body.trim().split('\n');
    final title = lines.first.trim();
    try {
      await repository.createTask(
        title: title.length > 200 ? title.substring(0, 200) : title,
        details: lines.length > 1 ? lines.skip(1).join('\n').trim() : '',
        sourceItemId: item.id,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Task saved on this device. Task sync is not available yet.',
            ),
          ),
        );
        widget.openTasks?.call();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not create a task from this note.');
      }
    }
  }

  Future<void> _delete(LocalItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move note to Recycle Bin?'),
        content: const Text(
          'The note will be removed from paired devices after sync. A recovery copy stays only on this device for 30 days.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _repository!.delete(item.id);
      if (mounted) {
        await _reload();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Moved to Recycle Bin on this device.'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  try {
                    await _repository!.restoreFromBin(item.id);
                    if (mounted) await _reload();
                  } catch (_) {
                    if (mounted) {
                      setState(
                        () => _error = 'Could not restore this note. Open Recycle Bin to retry.',
                      );
                    }
                  }
                },
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this item. Try again.');
      }
    }
  }

  Future<void> _quickPaste() async {
    if (_pasting || _repository == null) return;
    setState(() => _pasting = true);
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final body = data?.text?.trim() ?? '';
      if (body.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No text is available to paste.')),
          );
        }
        return;
      }
      final saved = await _repository!.pasteTextIfAbsent(body);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved
                  ? 'Pasted clipboard text as a new note.'
                  : 'This text is already saved on this device.',
            ),
          ),
        );
        if (saved) await _reload();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not paste the clipboard text. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _pasting = false);
    }
  }

  static _DetectedNoteType _detectType(LocalItem item) {
    if (item.isConflictCopy) return _DetectedNoteType.conflict;
    final body = item.body;
    final lines = body.split('\n');

    var checklistMatches = 0;
    for (final rawLine in lines) {
      final line = rawLine.trimLeft();
      if (line.startsWith('[ ] ') ||
          line.startsWith('[x] ') ||
          line.startsWith('[X] ') ||
          line.startsWith('- [ ] ') ||
          line.startsWith('- [x] ') ||
          line.startsWith('- [X] ')) {
        checklistMatches++;
      }
    }
    if (checklistMatches > 0) return _DetectedNoteType.checklist;

    if (body.contains('```') ||
        body.contains('=>') ||
        body.contains('final ') ||
        body.contains('class ') ||
        body.contains('function ') ||
        body.contains('import ') ||
        (body.contains('{') && body.contains('}'))) {
      return _DetectedNoteType.code;
    }

    return _DetectedNoteType.text;
  }

  static int _lineCount(String text) {
    if (text.isEmpty) return 1;
    var count = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) count++;
    }
    return count;
  }

  bool _matchesCategory(LocalItem item) {
    return switch (_category) {
      _NoteCategory.all => true,
      _NoteCategory.pinned => item.isPinned,
      _NoteCategory.code => _detectType(item) == _DetectedNoteType.code,
      _NoteCategory.checklist =>
        _detectType(item) == _DetectedNoteType.checklist,
    };
  }

  Color _bladeColor(_DetectedNoteType type, LocalItem item, ThemeData theme) {
    if (type == _DetectedNoteType.conflict) return const Color(0xFFA855F7);
    if (type == _DetectedNoteType.code) return const Color(0xFF38BDF8);
    if (type == _DetectedNoteType.checklist || item.isPinned) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFF34D399);
  }

  Widget _buildNoteContent(
    LocalItem item,
    _DetectedNoteType type,
    ThemeData theme,
  ) {
    final textTheme = theme.textTheme;
    final align = widget.appearance.settings.alignment.textAlign;
    final lines = item.body.split('\n');

    if (type == _DetectedNoteType.code) {
      final hasHeading = lines.length > 1 && !lines.first.contains('{');
      final title = hasHeading ? lines.first : null;
      final codeLines = (hasHeading ? lines.skip(1) : lines).take(4).toList();
      final isDark = theme.brightness == Brightness.dark;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.trim().isNotEmpty) ...[
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: align,
            ),
            const SizedBox(height: 8),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF070B12) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < codeLines.length; i++)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 18,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          codeLines[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF7DD3FC)
                                : const Color(0xFF0369A1),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      );
    }

    if (type == _DetectedNoteType.checklist) {
      final parsedItems = <({bool checked, String label})>[];
      String? header;
      for (final rawLine in lines) {
        final trimmed = rawLine.trimLeft();
        if (trimmed.startsWith('[x] ') ||
            trimmed.startsWith('[X] ') ||
            trimmed.startsWith('- [x] ') ||
            trimmed.startsWith('- [X] ')) {
          final label = trimmed
              .replaceFirst(RegExp(r'^(?:-\s*)?\[[xX]\]\s*'), '')
              .trim();
          parsedItems.add((checked: true, label: label));
        } else if (trimmed.startsWith('[ ] ') || trimmed.startsWith('- [ ] ')) {
          final label = trimmed
              .replaceFirst(RegExp(r'^(?:-\s*)?\[ \]\s*'), '')
              .trim();
          parsedItems.add((checked: false, label: label));
        } else if (header == null &&
            parsedItems.isEmpty &&
            trimmed.isNotEmpty) {
          header = trimmed;
        }
      }

      final visibleItems = parsedItems.take(4).toList();
      final doneCount = parsedItems.where((entry) => entry.checked).length;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null) ...[
            Text(
              header,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: align,
            ),
            const SizedBox(height: 8),
          ],
          for (final entry in visibleItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    entry.checked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 16,
                    color: entry.checked
                        ? const Color(0xFF34D399)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.label.isEmpty ? 'Untitled task' : entry.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        decoration: entry.checked
                            ? TextDecoration.lineThrough
                            : null,
                        color: entry.checked
                            ? theme.colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              )
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (parsedItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$doneCount of ${parsedItems.length} complete',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: const Color(0xFF34D399),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      );
    }

    final lineBreak = item.body.indexOf('\n');
    if (lineBreak < 0) {
      return Text(
        item.body,
        maxLines: 6,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodyLarge,
        textAlign: align,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.body.substring(0, lineBreak),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          textAlign: align,
        ),
        const SizedBox(height: 6),
        Text(
          item.body.substring(lineBreak + 1),
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: align,
        ),
      ],
    );
  }

  Widget _buildBadge(String label, Color color) {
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
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildNoteCard(LocalItem item, double width, ThemeData theme) {
    final type = _detectType(item);
    final bladeColor = _bladeColor(type, item, theme);
    final lines = _lineCount(item.body);
    final chars = item.body.length;
    final compact = width < 230;
    final menuKey = GlobalKey<PopupMenuButtonState<String>>();

    return SizedBox(
      width: width,
      child: Card.outlined(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: type == _DetectedNoteType.conflict
                ? const Color(0xFFA855F7).withValues(alpha: 0.6)
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: InkWell(
          key: Key('note-${item.id}'),
          onTap: () => _openEditor(item),
          onLongPress: () => menuKey.currentState?.showButtonMenu(),
          onSecondaryTap: () => menuKey.currentState?.showButtonMenu(),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The Monolith Accord vertical left accent blade
                Container(width: 4, color: bladeColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 10, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top metadata & badge row
                        Row(
                          children: [
                            if (type == _DetectedNoteType.conflict)
                              _buildBadge('RECOVERED', const Color(0xFFA855F7))
                            else if (type == _DetectedNoteType.code)
                              _buildBadge('#code', const Color(0xFF38BDF8))
                            else if (type == _DetectedNoteType.checklist)
                              _buildBadge('#todo', const Color(0xFFF59E0B))
                            else
                              _buildBadge('NOTE', const Color(0xFF34D399)),
                            const Spacer(),
                            if (item.isPinned)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.push_pin,
                                  size: 15,
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF34D399),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _buildNoteContent(item, type, theme),
                        if (_repository is LocalItemRepository) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${_folders.where((folder) => folder.id == item.folderId).map((folder) => folder.name).firstOrNull ?? 'Inbox'}'
                            '${item.topicIds.isEmpty ? '' : ' · ${item.topicIds.map((id) => _topics.where((topic) => topic.id == id).map((topic) => '#${topic.name}').firstOrNull ?? '').where((name) => name.isNotEmpty).join(' ')}'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                        const SizedBox(height: 10),
                        Divider(
                          height: 1,
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.25,
                          ),
                        ),
                        Row(
                          children: [
                            if (!compact)
                              Expanded(
                                child: Text(
                                  item.isConflictCopy
                                      ? 'Recovered edit'
                                      : '$lines lines · $chars chars',
                                  style: theme.textTheme.labelSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              )
                            else
                              const Spacer(),
                            if (width >= 380) ...[
                              IconButton(
                                tooltip: 'Copy note',
                                onPressed: () => _copy(item),
                                icon: const Icon(Icons.copy_outlined, size: 19),
                              ),
                              IconButton(
                                tooltip: item.isPinned
                                    ? 'Unpin note'
                                    : 'Pin note',
                                onPressed: () => _pin(item),
                                icon: Icon(
                                  item.isPinned
                                      ? Icons.push_pin
                                      : Icons.push_pin_outlined,
                                  size: 19,
                                ),
                              ),
                            ],
                            IconButton(
                              tooltip: 'Move note to Recycle Bin',
                              onPressed: () => _delete(item),
                              icon: const Icon(Icons.delete_outline, size: 19),
                            ),
                            PopupMenuButton<String>(
                              key: menuKey,
                              tooltip: 'Note actions',
                              onSelected: (action) {
                                if (action == 'edit') _openEditor(item);
                                if (action == 'copy') _copy(item);
                                if (action == 'pin') _pin(item);
                                if (action == 'task') _createTaskFromItem(item);
                                if (action == 'organize') _organize(item);
                                if (action == 'bin') _delete(item);
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                                const PopupMenuItem(
                                  value: 'copy',
                                  child: Text('Copy'),
                                ),
                                PopupMenuItem(
                                  value: 'pin',
                                  child: Text(item.isPinned ? 'Unpin' : 'Pin'),
                                ),
                                const PopupMenuItem(
                                  value: 'task',
                                  child: Text('Make task'),
                                ),
                                if (_repository is LocalItemRepository)
                                  const PopupMenuItem(
                                    value: 'organize',
                                    child: Text('Folder & topics'),
                                  ),
                                const PopupMenuItem(
                                  value: 'bin',
                                  child: Text('Move to Bin'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingCaptureCapsule(ThemeData theme) {
    final ready = _repository != null;
    final isDark = theme.brightness == Brightness.dark;
    final capsuleBg = isDark
        ? const Color(0xFF0C121E).withValues(alpha: 0.94)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.96);

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14,
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            key: const Key('floating-capture-capsule'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: capsuleBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.4),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    key: const Key('quick-paste'),
                    onPressed: ready && !_pasting ? _quickPaste : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.content_paste, size: 17),
                    label: const Text('Paste'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('new-note'),
                    onPressed: ready ? () => _openEditor() : null,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text(
                      'New Note',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const Key('quick-checklist'),
                    onPressed: ready
                        ? () => _openEditor(null, null, '[ ] \n[ ] ')
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.checklist, size: 17),
                    label: const Text('Checklist'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _loadGeneration++;
    _searchTimer?.cancel();
    _search.dispose();
    _peerSearch.dispose();
    final repository = _repository;
    if (repository != null && widget.openRepository == null) {
      unawaited(repository.close());
    }
    super.dispose();
  }

  Widget _deviceTabs() => Row(
    children: [
      Expanded(
        child: ChoiceChip(
          key: const Key('this-device-tab'),
          label: const Text('This device'),
          selected: !_showPeer,
          onSelected: (_) => _selectDevice(false),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: ChoiceChip(
          key: const Key('connected-device-tab'),
          label: const Text('Connected device'),
          selected: _showPeer,
          onSelected: (_) => _selectDevice(true),
        ),
      ),
    ],
  );

  Widget _buildPeerView(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = _peerSnapshot;
    final query = _peerSearch.text.trim().toLowerCase();
    final notes =
        snapshot?.notes
            .where(
              (item) =>
                  query.isEmpty || item.body.toLowerCase().contains(query),
            )
            .toList() ??
        const <LocalItem>[];
    final verifiedAt = snapshot?.verifiedAt.toLocal();
    final timestamp = verifiedAt == null
        ? null
        : '${verifiedAt.year}-${verifiedAt.month.toString().padLeft(2, '0')}-${verifiedAt.day.toString().padLeft(2, '0')} '
              '${verifiedAt.hour.toString().padLeft(2, '0')}:${verifiedAt.minute.toString().padLeft(2, '0')}';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _deviceTabs(),
            const SizedBox(height: 20),
            Text('Connected device', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              snapshot == null
                  ? 'No verified peer view yet. Pair both apps and tap Sync and verify in Devices.'
                  : 'Last verified $timestamp. This is a saved, read-only view of what was on the paired device at that time. It is not a live connection or an extra backup.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            if (widget.openDevices != null)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: widget.openDevices,
                  icon: const Icon(Icons.sync),
                  label: const Text('Open Devices to sync and verify'),
                ),
              ),
            if (snapshot != null) ...[
              const SizedBox(height: 16),
              TextField(
                key: const Key('peer-search'),
                controller: _peerSearch,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search last verified notes',
                ),
              ),
              const SizedBox(height: 16),
              if (notes.isEmpty)
                Text(
                  query.isEmpty
                      ? 'No text notes at last verification.'
                      : 'No matching notes.',
                )
              else
                for (final item in notes)
                  Card.outlined(
                    child: ListTile(
                      key: Key('peer-note-${item.id}'),
                      leading: Icon(
                        item.isConflictCopy
                            ? Icons.compare_outlined
                            : Icons.note_alt_outlined,
                      ),
                      title: Text(
                        item.body.split('\n').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        item.isConflictCopy
                            ? 'Recovered edit · Last verified'
                            : 'Read only · Last verified',
                      ),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Last verified peer note'),
                          content: SingleChildScrollView(
                            child: SelectableText(item.body),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_showPeer) return _buildPeerView(context);
    final theme = Theme.of(context);
    final filteredItems = _items.where(_matchesCategory).toList();

    return Stack(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 108),
              children: [
                _deviceTabs(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _folderFilter == null && _topicFilter == null
                                  ? 'Your notes'
                                  : _folderFilter != null
                                  ? _folders
                                            .where(
                                              (folder) =>
                                                  folder.id == _folderFilter,
                                            )
                                            .map((folder) => folder.name)
                                            .firstOrNull ??
                                        'Folder'
                                  : _topics
                                            .where(
                                              (topic) =>
                                                  topic.id == _topicFilter,
                                            )
                                            .map((topic) => topic.name)
                                            .firstOrNull ??
                                        'Topic',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (_items.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.14,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${filteredItems.length}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _grid ? 'Show list' : 'Show grid',
                      onPressed: () => setState(() => _grid = !_grid),
                      icon: Icon(
                        _grid
                            ? Icons.view_agenda_outlined
                            : Icons.grid_view_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Capture locally. Folders and topics help you find notes.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                if (_repository is LocalItemRepository) ...[
                  Row(
                    children: [
                      Text('Folders', style: theme.textTheme.titleSmall),
                      const Spacer(),
                      TextButton.icon(
                        key: const Key('new-folder'),
                        onPressed: () => _createCollection('folder'),
                        icon: const Icon(
                          Icons.create_new_folder_outlined,
                          size: 18,
                        ),
                        label: const Text('New folder'),
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          key: const Key('all-folders'),
                          label: const Text('All notes'),
                          selected:
                              _folderFilter == null && _topicFilter == null,
                          onSelected: (_) {
                            setState(() {
                              _folderFilter = null;
                              _topicFilter = null;
                            });
                            unawaited(_reload());
                          },
                        ),
                        const SizedBox(width: 8),
                        for (final folder in _folders) ...[
                          InputChip(
                            key: Key('folder-${folder.id}'),
                            label: Text(folder.name),
                            selected: _folderFilter == folder.id,
                            onPressed: () {
                              setState(() {
                                _folderFilter = folder.id;
                                _topicFilter = null;
                              });
                              unawaited(_reload());
                            },
                            onDeleted:
                                folder.id == LocalItemRepository.inboxFolderId
                                ? null
                                : () => _collectionActions(folder),
                            deleteIcon: const Icon(Icons.more_horiz, size: 18),
                            deleteButtonTooltipMessage:
                                'Manage ${folder.name} folder',
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('Topics', style: theme.textTheme.titleSmall),
                      const Spacer(),
                      TextButton.icon(
                        key: const Key('new-topic'),
                        onPressed: () => _createCollection('topic'),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New topic'),
                      ),
                    ],
                  ),
                  if (_topics.isEmpty)
                    Text(
                      'Add a topic to group notes across folders.',
                      style: theme.textTheme.bodySmall,
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final topic in _topics) ...[
                            InputChip(
                              key: Key('topic-${topic.id}'),
                              label: Text('#${topic.name}'),
                              selected: _topicFilter == topic.id,
                              onPressed: () {
                                setState(() {
                                  _topicFilter = topic.id;
                                  _folderFilter = null;
                                });
                                unawaited(_reload());
                              },
                              onDeleted: () => _collectionActions(topic),
                              deleteIcon: const Icon(
                                Icons.more_horiz,
                                size: 18,
                              ),
                              deleteButtonTooltipMessage:
                                  'Manage ${topic.name} topic',
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _search,
                  key: const Key('inbox-search'),
                  onChanged: (value) {
                    setState(() {});
                    _queueSearch(value);
                  },
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search notes, code, checklists…',
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                              unawaited(_reload());
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      label: Text('All (${_items.length + _photos.length})'),
                      selected: _category == _NoteCategory.all,
                      onSelected: (_) =>
                          setState(() => _category = _NoteCategory.all),
                    ),
                    FilterChip(
                      label: const Text('Pinned'),
                      avatar: const Icon(Icons.push_pin_outlined, size: 17),
                      selected: _category == _NoteCategory.pinned,
                      onSelected: (selected) => setState(
                        () => _category = selected
                            ? _NoteCategory.pinned
                            : _NoteCategory.all,
                      ),
                    ),
                    FilterChip(
                      label: const Text('#code'),
                      avatar: const Icon(Icons.code, size: 17),
                      selected: _category == _NoteCategory.code,
                      onSelected: (selected) => setState(
                        () => _category = selected
                            ? _NoteCategory.code
                            : _NoteCategory.all,
                      ),
                    ),
                    FilterChip(
                      label: const Text('#todo'),
                      avatar: const Icon(Icons.checklist, size: 17),
                      selected: _category == _NoteCategory.checklist,
                      onSelected: (selected) => setState(
                        () => _category = selected
                            ? _NoteCategory.checklist
                            : _NoteCategory.all,
                      ),
                    ),
                    ActionChip(
                      key: const Key('open-files'),
                      onPressed: _repository == null ? null : _openFiles,
                      avatar: const Icon(Icons.file_open_outlined, size: 17),
                      label: const Text('Open files'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  TextButton(
                    onPressed: _repository == null ? _open : _reload,
                    child: const Text('Retry storage'),
                  ),
                ],
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (filteredItems.isEmpty &&
                    (_category != _NoteCategory.all || _photos.isEmpty))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Icon(
                          Icons.note_alt_outlined,
                          size: 40,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _search.text.isNotEmpty
                              ? 'No notes match this search.'
                              : _category != _NoteCategory.all
                              ? 'No notes in this filter.'
                              : 'Nothing saved yet. Tap New Note below to capture.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (filteredItems.any((item) => item.isPinned))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFF59E0B),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _category == _NoteCategory.pinned
                                ? 'PINNED'
                                : 'PINNED & RECENT NOTES',
                            style: theme.textTheme.labelMedium?.copyWith(
                              letterSpacing: 1.1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (filteredItems.any((item) => item.isConflictCopy))
                    Card.filled(
                      color: const Color(0xFFA855F7).withValues(alpha: 0.14),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          'Review two edits: both versions were kept. Open the recovered edit and compare it with the original note if it is still present. Merge or move the extra copy to Bin when finished.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = _grid
                          ? (constraints.maxWidth >= 760 ? 3 : 2)
                          : (constraints.maxWidth >= 760 ? 2 : 1);
                      const gap = 12.0;
                      final width =
                          (constraints.maxWidth - (columns - 1) * gap) /
                          columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final item in filteredItems)
                            _buildNoteCard(item, width, theme),
                          if (_category == _NoteCategory.all)
                            for (final photo in _photos)
                              _buildPhotoCard(photo, width),
                        ],
                      );
                    },
                  ),
                  if (_items.length == 100)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Showing the newest 100 notes. Search to find older notes.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        _buildFloatingCaptureCapsule(theme),
      ],
    );
  }
}
