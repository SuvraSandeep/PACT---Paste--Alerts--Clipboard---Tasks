import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

import '../../app/pact_app.dart';
import '../../data/local_item_repository.dart';
import 'folder_lock_service.dart';
import 'inbox_controller.dart';
import 'note_editor_page.dart';
import 'note_organizer_sheet.dart';
import 'system_bridge.dart';
import 'txt_file_service.dart';
import '../../settings/appearance_settings.dart';
import '../../sync/web_relay_client.dart';
import 'sample_workspace.dart';
import 'document_capture_service.dart';

enum _NoteCategory { all, pinned, photos, code }

enum _DetectedNoteType { conflict, code, checklist, text }

enum _CaptureAction { photo, text, both }

class _CaptureDecision {
  const _CaptureDecision(this.action, this.text);
  final _CaptureAction action;
  final String text;
}

class _CapturePreviewSheet extends StatefulWidget {
  const _CapturePreviewSheet({
    required this.image,
    required this.scanned,
    required this.recognizedText,
    required this.ocrError,
  });

  final File image;
  final bool scanned;
  final String recognizedText;
  final String? ocrError;

  @override
  State<_CapturePreviewSheet> createState() => _CapturePreviewSheetState();
}

class _CapturePreviewSheetState extends State<_CapturePreviewSheet> {
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.recognizedText);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save(_CaptureAction action) {
    Navigator.pop(context, _CaptureDecision(action, _text.text));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.scanned ? 'Clean scan' : 'New photo',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 170,
              child: Image.file(widget.image, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            Text(
              widget.ocrError ??
                  (widget.recognizedText.isEmpty
                      ? 'No readable Latin text found. Keep the photo or try better lighting.'
                      : 'Possible document text found. Check and edit before saving; line breaks may need correction.'),
            ),
            if (widget.recognizedText.isNotEmpty) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                maxLines: 7,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Extracted text (editable)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _save(_CaptureAction.photo),
              child: const Text('Save photo'),
            ),
            if (widget.recognizedText.isNotEmpty) ...[
              OutlinedButton(
                onPressed: () => _save(_CaptureAction.both),
                child: const Text('Save photo and text'),
              ),
              TextButton(
                onPressed: () => _save(_CaptureAction.text),
                child: const Text('Save text only'),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Discard'),
            ),
          ],
        ),
      ),
    ),
  );
}

class InboxPanel extends StatefulWidget {
  const InboxPanel({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
    this.openDevices,
    this.openTasks,
    this.controller,
    this.viewInBrowser,
    this.folderLock,
    this.todoMode = false,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;
  final VoidCallback? openDevices;
  final VoidCallback? openTasks;
  final InboxWorkspaceController? controller;
  final Future<void> Function(WebSyncScope scope)? viewInBrowser;
  final FolderLockService? folderLock;
  final bool todoMode;

  @override
  State<InboxPanel> createState() => _InboxPanelState();
}

class _InboxPanelState extends State<InboxPanel> {
  bool get _canCaptureImage =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _search = TextEditingController();
  final _peerSearch = TextEditingController();
  ItemStore? _repository;
  List<LocalItem> _items = const [];
  List<LocalPhoto> _photos = const [];
  Map<String, List<LocalPhoto>> _notePhotos = const {};
  List<PactCollection> _folders = const [];
  List<PactCollection> _topics = const [];
  final PlatformSystemBridge _systemBridge = PlatformSystemBridge();
  NfcStatus? _nfcStatus;
  bool _nfcChecking = false;
  String? _folderFilter;
  String? _topicFilter;
  PeerNoteSnapshot? _peerSnapshot;
  bool _showPeer = false;
  Timer? _searchTimer;
  int _loadGeneration = 0;
  bool _loading = true;
  bool _grid = false;
  bool _pasting = false;
  bool _capturing = false;
  bool _showStarterGuide = true;
  _NoteCategory _category = _NoteCategory.all;
  String? _error;
  bool _syncingFromController = false;
  InboxFilterView _controllerView = InboxFilterView.all;
  final Set<String> _standaloneUnlockedFolders = <String>{};
  Set<String> _lastUnlockedControllerIds = const {};

  bool get _shellManaged => widget.controller != null;
  FolderLockService get _lockService =>
      widget.folderLock ?? const PlatformFolderLockService();

  bool _isFolderUnlocked(String? folderId) {
    if (folderId == null) return false;
    return widget.controller?.isFolderUnlocked(folderId) ??
        _standaloneUnlockedFolders.contains(folderId);
  }

  void _markFolderUnlocked(String folderId) {
    if (widget.controller != null) {
      widget.controller!.markFolderUnlocked(folderId);
    } else {
      setState(() => _standaloneUnlockedFolders.add(folderId));
    }
    unawaited(_updateSecureScreen());
  }

  void _lockFolderNow([String? folderId]) {
    if (widget.controller != null) {
      widget.controller!.lockAllFolders();
    } else {
      setState(() {
        if (folderId == null) {
          _standaloneUnlockedFolders.clear();
        } else {
          _standaloneUnlockedFolders.remove(folderId);
        }
      });
    }
    unawaited(_lockService.setSecureScreen(false));
    unawaited(_reload());
  }

  PactCollection? get _activeFolderRecord => _folderFilter == null
      ? null
      : _folders.where((f) => f.id == _folderFilter).firstOrNull;

  bool get _isCurrentFolderLocked {
    final folder = _activeFolderRecord;
    if (folder != null) {
      return folder.isLocked && !_isFolderUnlocked(folder.id);
    }
    if (_topicFilter != null) {
      final topic = _topics.where((t) => t.id == _topicFilter).firstOrNull;
      final parentId =
          topic?.parentFolderId ?? LocalItemRepository.inboxFolderId;
      final parent = _folders.where((f) => f.id == parentId).firstOrNull;
      return parent != null && parent.isLocked && !_isFolderUnlocked(parent.id);
    }
    return false;
  }

  bool get _isViewingUnlockedPrivateFolder {
    final folder = _activeFolderRecord;
    return folder != null && folder.isLocked && _isFolderUnlocked(folder.id);
  }

  Future<void> _updateSecureScreen() async {
    await _lockService.setSecureScreen(_isViewingUnlockedPrivateFolder);
  }

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    unawaited(_open());
  }

  @override
  void didUpdateWidget(InboxPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onWorkspaceControllerChanged);
      _attachController(widget.controller);
    }
  }

  void _attachController(InboxWorkspaceController? controller) {
    if (controller == null) return;
    _bindControllerCallbacks(controller);
    _applyControllerFilterState(controller, reloadIfNeeded: false);
    controller.addListener(_onWorkspaceControllerChanged);
  }

  void _bindControllerCallbacks(InboxWorkspaceController controller) {
    controller.onNewNote = () {
      if (_isCurrentFolderLocked) {
        final target = _activeFolderRecord;
        if (target != null) unawaited(_unlockFolderInteractive(target));
        return;
      }
      _openEditor();
    };
    controller.onQuickPaste = _quickPaste;
    controller.onOpenFiles = _openFiles;
    controller.onCreateFolder = () => _createCollection('folder');
    controller.onCreateTopic = () => _createCollection('topic');
    controller.onAddTopicInFolder = (folder) =>
        _createCollection('topic', parentFolderId: folder.id);
    controller.onToggleFolderLock = _toggleFolderLock;
    controller.onUnlockFolder = _unlockFolderInteractive;
    controller.onCollectionActions = _collectionActions;
  }

  _NoteCategory _categoryForView(InboxFilterView view) => switch (view) {
    InboxFilterView.pinned => _NoteCategory.pinned,
    InboxFilterView.photos => _NoteCategory.photos,
    InboxFilterView.code => _NoteCategory.code,
    _ => _NoteCategory.all,
  };

  void _applyControllerFilterState(
    InboxWorkspaceController controller, {
    required bool reloadIfNeeded,
  }) {
    final nextShowPeer = controller.view == InboxFilterView.peer;
    final nextFolder = controller.folderId;
    final nextTopic = controller.topicId;
    final nextSearch = controller.searchQuery;
    final nextGrid = controller.grid;
    final nextCategory = _categoryForView(controller.view);
    final viewChanged = _controllerView != controller.view;

    final queryChanged =
        _folderFilter != nextFolder ||
        _topicFilter != nextTopic ||
        _search.text != nextSearch;
    final peerChanged = _showPeer != nextShowPeer;

    if (nextSearch != _search.text) {
      _search.text = nextSearch;
    }

    final unlockedChanged =
        _lastUnlockedControllerIds.length !=
            controller.unlockedFolderIds.length ||
        !_lastUnlockedControllerIds.containsAll(controller.unlockedFolderIds);
    _lastUnlockedControllerIds = Set.of(controller.unlockedFolderIds);

    final uiChanged =
        viewChanged ||
        queryChanged ||
        peerChanged ||
        unlockedChanged ||
        _grid != nextGrid ||
        _category != nextCategory;

    if (!uiChanged) return;

    if (mounted) {
      setState(() {
        _controllerView = controller.view;
        _showPeer = nextShowPeer;
        _folderFilter = nextFolder;
        _topicFilter = nextTopic;
        _grid = nextGrid;
        _category = nextCategory;
      });
    } else {
      _controllerView = controller.view;
      _showPeer = nextShowPeer;
      _folderFilter = nextFolder;
      _topicFilter = nextTopic;
      _grid = nextGrid;
      _category = nextCategory;
    }

    unawaited(_updateSecureScreen());

    if (!reloadIfNeeded) return;
    if (peerChanged && _showPeer) {
      unawaited(_refreshPeerSnapshot());
    } else if (queryChanged || unlockedChanged || (peerChanged && !_showPeer)) {
      _queueSearch('');
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pushControllerSnapshot();
      });
    }
  }

  void _onWorkspaceControllerChanged() {
    final controller = widget.controller;
    if (controller == null || _syncingFromController) return;
    _bindControllerCallbacks(controller);
    _applyControllerFilterState(controller, reloadIfNeeded: true);
  }

  bool _isFolderRecordLocked(String folderId) {
    for (final folder in _folders) {
      if (folder.id == folderId && folder.isLocked) return true;
    }
    return false;
  }

  int _publicNotesWithPhotosCount() {
    var count = 0;
    for (final item in _items) {
      if (isTodoNoteBody(item.body)) continue;
      if (_isFolderRecordLocked(item.folderId)) continue;
      if ((_notePhotos[item.id] ?? const <LocalPhoto>[]).isNotEmpty) {
        count++;
      }
    }
    return count;
  }

  void _pushControllerSnapshot() {
    final controller = widget.controller;
    if (controller == null) return;
    final locked = _isCurrentFolderLocked;
    final filteredCount = locked ? 0 : _items.where(_matchesCategory).length;
    final notesOnly = _items.where((i) => !isTodoNoteBody(i.body)).toList();
    final todoOnlyCount = _items.where((i) => isTodoNoteBody(i.body)).length;
    final photoNotesCount = _publicNotesWithPhotosCount();
    final visibleCount = switch (controller.view) {
      InboxFilterView.photos => photoNotesCount,
      InboxFilterView.all =>
        locked
            ? 0
            : filteredCount +
                  (!widget.todoMode && _category == _NoteCategory.all
                      ? _photos.where((p) => p.noteId == null).length
                      : 0),
      InboxFilterView.peer => _peerSnapshot?.notes.length ?? 0,
      _ => filteredCount,
    };
    _syncingFromController = true;
    try {
      controller.updateSnapshot(
        ready: _repository != null,
        pasting: _pasting,
        supportsCollections: _repository is LocalItemRepository,
        totalNotesCount: notesOnly.length,
        pinnedCount:
            (widget.todoMode
                    ? _items.where((i) => isTodoNoteBody(i.body))
                    : notesOnly)
                .where((item) => item.isPinned)
                .length,
        photosCount: photoNotesCount,
        todoCount: todoOnlyCount,
        visibleCount: visibleCount,
        folders: _folders,
        topics: _topics,
        folderId: _folderFilter,
        topicId: _topicFilter,
      );
    } finally {
      _syncingFromController = false;
    }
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
      if (mounted) {
        setState(() => _peerSnapshot = snapshot);
        _pushControllerSnapshot();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not read the last verified peer view.');
      }
    }
  }

  Future<void> _loadSampleDemoNotes() async {
    final repository = _repository;
    if (repository == null || _pasting) return;
    setState(() {
      _pasting = true;
      _error = null;
    });
    try {
      final added = await SampleWorkspace.load(repository);
      if (mounted) await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              added == 0
                  ? 'Sample notes are already here.'
                  : 'Added $added fake sample notes in PACT Samples.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load sample notes: $e');
    } finally {
      if (mounted) {
        setState(() => _pasting = false);
        _pushControllerSnapshot();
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
      if (repository is LocalItemRepository &&
          _folderFilter == LocalItemRepository.smartTagsFolderId) {
        await repository.ensureSmartTagsFolder();
      }
      final isPhotosFilter =
          _controllerView == InboxFilterView.photos ||
          _category == _NoteCategory.photos;
      final allowLocked =
          !isPhotosFilter &&
          _folderFilter != null &&
          _isFolderUnlocked(_folderFilter);
      final items = repository is LocalItemRepository
          ? await repository.listCollectionItems(
              query: _search.text,
              folderId: _folderFilter,
              topicId: _topicFilter,
              allowLocked: allowLocked,
            )
          : await repository.listItems(query: _search.text);
      final photos = repository is LocalItemRepository
          ? await repository.listPhotos(
              query: _search.text,
              folderId: _folderFilter,
              topicId: _topicFilter,
              allowLocked: allowLocked,
            )
          : const <LocalPhoto>[];
      final folders = repository is LocalItemRepository
          ? await repository.listCollections('folder')
          : const <PactCollection>[];
      final topics = repository is LocalItemRepository
          ? await repository.listCollections('topic')
          : const <PactCollection>[];
      final notePhotos = repository is LocalItemRepository
          ? await repository.photosForNotes([
              for (final item in items) item.id,
            ], allowLocked: allowLocked)
          : const <String, List<LocalPhoto>>{};
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _items = items;
          _photos = photos;
          _notePhotos = notePhotos;
          _folders = folders;
          _topics = topics;
          _loading = false;
          _error = null;
        });
        _pushControllerSnapshot();
        unawaited(_updateSecureScreen());
        if (_folderFilter == LocalItemRepository.smartTagsFolderId &&
            _nfcStatus == null &&
            !_nfcChecking) {
          unawaited(_refreshNfcStatus());
        }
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
          isTodoMode:
              widget.todoMode || (item != null && isTodoNoteBody(item.body)),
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
    if (_isCurrentFolderLocked) {
      final target = _activeFolderRecord;
      if (target != null) await _unlockFolderInteractive(target);
      return;
    }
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

  Future<void> _captureImage({String? mode}) async {
    if (_capturing || !_canCaptureImage) return;
    if (_isCurrentFolderLocked) {
      final target = _activeFolderRecord;
      if (target != null) await _unlockFolderInteractive(target);
      return;
    }
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    final choice =
        mode ??
        await showModalBottomSheet<String>(
          context: context,
          builder: (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Take photo'),
                  subtitle: const Text('Keep the original camera image'),
                  onTap: () => Navigator.pop(context, 'photo'),
                ),
                ListTile(
                  leading: const Icon(Icons.document_scanner_outlined),
                  title: const Text('Scan a document'),
                  subtitle: const Text(
                    'Detect edges, crop and improve readability',
                  ),
                  onTap: () => Navigator.pop(context, 'scan'),
                ),
              ],
            ),
          ),
        );
    if (choice == null || !mounted) return;
    setState(() => _capturing = true);
    var photoSaved = false;
    try {
      const capture = DocumentCaptureService();
      final image = choice == 'scan'
          ? await capture.scanDocument()
          : await capture.takePhoto();
      if (image == null || !mounted) return;
      String recognizedText = '';
      String? ocrError;
      try {
        recognizedText = await capture.readText(image);
      } catch (_) {
        ocrError =
            'Text detection was unavailable. You can still save the photo.';
      }
      if (!mounted) return;
      final decision = await showModalBottomSheet<_CaptureDecision>(
        context: context,
        isScrollControlled: true,
        builder: (context) => _CapturePreviewSheet(
          image: image,
          scanned: choice == 'scan',
          recognizedText: recognizedText,
          ocrError: ocrError,
        ),
      );
      if (decision == null || !mounted) return;
      final editedText = decision.text.trim();
      final folderId = _folderFilter ?? LocalItemRepository.inboxFolderId;
      final topicIds = _topicFilter == null ? <String>[] : [_topicFilter!];
      if (decision.action == _CaptureAction.photo ||
          decision.action == _CaptureAction.both) {
        await repository.importPhoto(
          choice == 'scan' ? 'Document scan.jpg' : 'Camera photo.jpg',
          image.openRead(),
          folderId: folderId,
          topicIds: topicIds,
        );
        photoSaved = true;
      }
      if ((decision.action == _CaptureAction.text ||
              decision.action == _CaptureAction.both) &&
          editedText.isNotEmpty) {
        await repository.createTextInFolder(
          editedText,
          folderId,
          topicIds: topicIds,
        );
      }
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved here. Tap Sync to send it to your own device.'),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = photoSaved
              ? 'Photo was saved, but text could not be saved. Check Photos before trying again.'
              : 'Camera or document scan did not finish. No new item was saved. Try Take photo or Open files.',
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move photo to Recycle Bin?'),
        content: const Text(
          'The photo will be removed from paired devices after sync. A recovery copy stays only on this device for 30 days.',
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
      await repository.movePhotoToBin(photo.id);
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Photo moved to this device’s Bin. The deletion syncs, but the Bin copy does not.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not move this photo to Bin. Try again.');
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

  static String _webNoteLabel(LocalItem item) {
    final flat = item.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) return 'Single note · (empty)';
    return 'Single note · ${flat.length <= 36 ? flat : '${flat.substring(0, 36)}…'}';
  }

  Future<String?> _askCollectionName(String label, {String? initial}) async {
    return askCollectionName(
      context,
      label,
      initial: initial,
      actionLabel: 'Save',
    );
  }

  Future<({String name, bool isLocked})?> _askNewFolderDialog() =>
      showDialog<({String name, bool isLocked})>(
        context: context,
        builder: (_) => const _NewFolderDialog(),
      );

  Future<String?> _askPasscodeDialog({
    required String title,
    required String hint,
    required String actionLabel,
    bool confirm = false,
  }) => showDialog<String>(
    context: context,
    builder: (_) => _FolderPasscodeDialog(
      title: title,
      hint: hint,
      actionLabel: actionLabel,
      confirm: confirm,
    ),
  );

  Future<({bool ok, String? passcodeHash})> _prepareNewFolderLock(
    String folderName,
  ) async {
    if (await _lockService.supportsDeviceAuth) {
      final ok = await _lockService.authenticateWithDevice(
        'Authenticate to lock "$folderName"',
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Private lock canceled.')));
      }
      return (ok: ok, passcodeHash: null);
    }
    if (Platform.isAndroid) {
      if (mounted) {
        setState(
          () => _error = 'Set a phone screen lock in Android Settings to use private folders.',
        );
      }
      return (ok: false, passcodeHash: null);
    }
    final passcode = await _askPasscodeDialog(
      title: 'Lock "$folderName" as private',
      hint: 'Folder passcode (4+ chars)',
      actionLabel: 'Lock folder',
      confirm: true,
    );
    if (passcode == null) return (ok: false, passcodeHash: null);
    return (ok: true, passcodeHash: await hashFolderPasscode(passcode));
  }

  Future<bool> _unlockFolderInteractive(PactCollection folder) async {
    if (!folder.isLocked || _isFolderUnlocked(folder.id)) return true;
    final repository = _repository;
    if (repository is! LocalItemRepository) return false;
    var ok = false;
    if (folder.hasPasscode) {
      final passcode = await _askPasscodeDialog(
        title: 'Unlock "${folder.name}"',
        hint: 'Enter folder passcode',
        actionLabel: 'Unlock',
      );
      if (passcode == null) return false;
      ok = await repository.checkFolderPasscode(folder.id, passcode);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Incorrect folder passcode.')),
        );
      }
    } else if (await _lockService.supportsDeviceAuth) {
      ok = await _lockService.authenticateWithDevice('Unlock "${folder.name}"');
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Folder stayed locked.')));
      }
    } else if (mounted) {
      setState(
        () => _error = 'Set a phone screen lock in Android Settings to unlock this private folder.',
      );
    }
    if (!ok || !mounted) return false;
    _markFolderUnlocked(folder.id);
    await _reload();
    return true;
  }

  Future<void> _toggleFolderLock(PactCollection folder) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    if (folder.isLocked) {
      final unlocked = await _unlockFolderInteractive(folder);
      if (!unlocked || !mounted) return;
      await repository.setFolderLocked(folder.id, locked: false);
      _lockFolderNow(folder.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Removed private lock from "${folder.name}".'),
          ),
        );
      }
      return;
    }
    final prep = await _prepareNewFolderLock(folder.name);
    if (!prep.ok || !mounted) return;
    await repository.setFolderLocked(
      folder.id,
      locked: true,
      passcodeHash: prep.passcodeHash,
    );
    _lockFolderNow(folder.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${folder.name}" is now locked as private and hidden from All notes.',
          ),
        ),
      );
    }
  }

  Future<void> _createCollection(String kind, {String? parentFolderId}) async {
    final repository = _repository;
    if (repository is! LocalItemRepository) return;
    if (kind == 'folder') {
      final choice = await _askNewFolderDialog();
      if (choice == null) return;
      String? passcodeHash;
      if (choice.isLocked) {
        final prep = await _prepareNewFolderLock(choice.name.trim());
        if (!prep.ok || !mounted) return;
        passcodeHash = prep.passcodeHash;
      }
      try {
        final created = await repository.createCollection(
          'folder',
          choice.name,
          isLocked: choice.isLocked,
          passcodeHash: passcodeHash,
        );
        if (!mounted) return;
        if (choice.isLocked) _markFolderUnlocked(created.id);
        if (widget.controller != null) {
          widget.controller!.selectFolder(created.id);
        } else {
          setState(() {
            _folderFilter = created.id;
            _topicFilter = null;
          });
        }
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
      return;
    }

    final targetFolder =
        parentFolderId ?? _folderFilter ?? LocalItemRepository.inboxFolderId;
    final folderRecord = _folders
        .where((f) => f.id == targetFolder)
        .firstOrNull;
    if (folderRecord != null &&
        folderRecord.isLocked &&
        !_isFolderUnlocked(folderRecord.id)) {
      final unlocked = await _unlockFolderInteractive(folderRecord);
      if (!unlocked || !mounted) return;
    }

    final name = await _askCollectionName('topic');
    if (name == null) return;
    try {
      final created = await repository.createCollection(
        'topic',
        name,
        parentFolderId: targetFolder,
      );
      if (!mounted) return;
      if (widget.controller != null) {
        widget.controller!.selectTopicInFolder(targetFolder, created.id);
      } else {
        setState(() {
          _folderFilter = targetFolder;
          _topicFilter = created.id;
        });
      }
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
    final isInbox = collection.id == LocalItemRepository.inboxFolderId;
    if (collection.kind == 'folder' &&
        collection.isLocked &&
        !_isFolderUnlocked(collection.id)) {
      final unlocked = await _unlockFolderInteractive(collection);
      if (!unlocked || !mounted) return;
    }
    final parentLocked =
        collection.kind == 'topic' &&
        _folders.any(
          (f) =>
              f.id ==
                  (collection.parentFolderId ??
                      LocalItemRepository.inboxFolderId) &&
              f.isLocked,
        );

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(collection.name),
              subtitle: Text(
                collection.kind == 'folder'
                    ? (collection.isLocked ? 'Private folder' : 'Folder')
                    : 'Topic inside folder',
              ),
            ),
            if (collection.kind == 'folder')
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('New topic inside folder'),
                onTap: () => Navigator.pop(sheetContext, 'add_topic'),
              ),
            if (collection.kind == 'folder')
              ListTile(
                leading: Icon(
                  collection.isLocked
                      ? Icons.lock_open_outlined
                      : Icons.lock_outline,
                ),
                title: Text(
                  collection.isLocked
                      ? 'Remove private lock'
                      : 'Lock folder as private',
                ),
                onTap: () => Navigator.pop(sheetContext, 'toggle_lock'),
              ),
            if (!(collection.kind == 'folder' && collection.isLocked) &&
                !parentLocked)
              ListTile(
                leading: const Icon(Icons.public_outlined),
                title: Text(
                  collection.kind == 'folder'
                      ? 'View folder in browser'
                      : 'View topic in browser',
                ),
                onTap: () => Navigator.pop(sheetContext, 'web'),
              ),
            if (!isInbox)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: const Text('Rename'),
                onTap: () => Navigator.pop(sheetContext, 'rename'),
              ),
            if (!isInbox)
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
      if (action == 'add_topic') {
        await _createCollection('topic', parentFolderId: collection.id);
        return;
      } else if (action == 'toggle_lock') {
        await _toggleFolderLock(collection);
        return;
      } else if (action == 'web') {
        if (widget.viewInBrowser == null) return;
        await widget.viewInBrowser!(
          WebSyncScope(
            kind: collection.kind == 'folder'
                ? WebSyncScopeKind.folder
                : WebSyncScopeKind.topic,
            targetId: collection.id,
            label:
                '${collection.kind == 'folder' ? 'Folder' : 'Topic'} · ${collection.name}',
          ),
        );
        return;
      } else if (action == 'rename') {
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
        if (_folderFilter == collection.id) {
          _folderFilter = null;
          _topicFilter = null;
          widget.controller?.selectView(InboxFilterView.all);
        } else if (_topicFilter == collection.id) {
          _topicFilter = null;
          if (_folderFilter != null) {
            widget.controller?.selectFolder(_folderFilter);
          } else {
            widget.controller?.selectView(InboxFilterView.all);
          }
        }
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
      if (mounted) {
        setState(() => _pasting = false);
        _pushControllerSnapshot();
      }
    }
  }

  static _DetectedNoteType _detectType(LocalItem item) {
    if (item.isConflictCopy) return _DetectedNoteType.conflict;
    final body = item.body;
    if (isTodoNoteBody(body)) return _DetectedNoteType.checklist;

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
    final isTodo = isTodoNoteBody(item.body);
    if (widget.todoMode) {
      if (!isTodo) return false;
    } else {
      if (isTodo) return false;
    }
    return switch (_category) {
      _NoteCategory.all => true,
      _NoteCategory.pinned => item.isPinned,
      _NoteCategory.photos =>
        !_isFolderRecordLocked(item.folderId) &&
            (_notePhotos[item.id] ?? const <LocalPhoto>[]).isNotEmpty,
      _NoteCategory.code => _detectType(item) == _DetectedNoteType.code,
    };
  }

  String? _noteTopicTitle(LocalItem item) {
    final names = <String>[];
    for (final topicId in item.topicIds) {
      for (final topic in _topics) {
        if (topic.id == topicId && topic.name.trim().isNotEmpty) {
          names.add(topic.name.trim());
          break;
        }
      }
    }
    if (names.isNotEmpty) return names.join(' · ');
    if (item.isConflictCopy) return 'Recovered edit';
    return null;
  }

  Future<void> _toggleTodoLineOnCard(LocalItem item, int lineIndex) async {
    final repository = _repository;
    if (repository == null) return;
    final entries = parseTodoLines(item.body);
    if (lineIndex < 0 || lineIndex >= entries.length) return;
    entries[lineIndex].done = !entries[lineIndex].done;
    final updatedBody = serializeTodoLines(entries);
    if (updatedBody.isEmpty) return;
    try {
      await repository.updateText(item.id, updatedBody);
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not update to-do item. Try again.');
      }
    }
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
    final topicTitle = _noteTopicTitle(item);

    if (type == _DetectedNoteType.code) {
      final codeLines = lines.take(4).toList();
      final isDark = theme.brightness == Brightness.dark;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (topicTitle != null && topicTitle.isNotEmpty) ...[
            Text(
              topicTitle,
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
              color: PactThemePalette.resolve(theme).input,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.colorScheme.outlineVariant),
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
                                ? PactThemePalette.resolve(theme).accent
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
      final parsedItems = parseTodoLines(item.body)
          .where((e) => e.text.trim().isNotEmpty)
          .toList();
      final visibleCount = parsedItems.length > 5 ? 5 : parsedItems.length;
      final doneCount = parsedItems.where((entry) => entry.done).length;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (topicTitle != null && topicTitle.isNotEmpty) ...[
            Text(
              topicTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: align,
            ),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < visibleCount; i++)
            InkWell(
              key: Key('todo-card-toggle-${item.id}-$i'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => unawaited(_toggleTodoLineOnCard(item, i)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      parsedItems[i].done
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 18,
                      color: parsedItems[i].done
                          ? const Color(0xFF34D399)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        parsedItems[i].text.isEmpty
                            ? 'Untitled task'
                            : parsedItems[i].text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          decoration: parsedItems[i].done
                              ? TextDecoration.lineThrough
                              : null,
                          color: parsedItems[i].done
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
            ),
          if (parsedItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '$doneCount of ${parsedItems.length} complete',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: Color(0xFF34D399),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      );
    }

    if (topicTitle != null && topicTitle.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            topicTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            textAlign: align,
          ),
          const SizedBox(height: 6),
          Text(
            item.body,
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

    return Text(
      item.body,
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodyLarge,
      textAlign: align,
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

  Future<void> _refreshNfcStatus() async {
    if (_nfcChecking) return;
    if (mounted) setState(() => _nfcChecking = true);
    try {
      final status = await _systemBridge.nfcStatus();
      if (mounted) setState(() => _nfcStatus = status);
    } catch (_) {
      if (mounted) {
        setState(
          () => _nfcStatus = const NfcStatus(supported: false, enabled: false),
        );
      }
    } finally {
      if (mounted) setState(() => _nfcChecking = false);
    }
  }

  Future<void> _openSmartTagsFolder() async {
    final repo = _repository;
    if (repo is LocalItemRepository) {
      await repo.ensureSmartTagsFolder();
    }
    if (!mounted) return;
    setState(() {
      _folderFilter = LocalItemRepository.smartTagsFolderId;
      _topicFilter = null;
    });
    await _reload();
    unawaited(_refreshNfcStatus());
  }

  Future<void> _scanSmartTag() async {
    final status = await _systemBridge.nfcStatus();
    if (!mounted) return;
    setState(() => _nfcStatus = status);
    if (!status.supported) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('NFC is not available on this device.')),
      );
      return;
    }
    if (!status.enabled) {
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Turn on NFC'),
          content: const Text(
            'NFC is turned off. Enable NFC in device settings, then come back and tap a non-payment NDEF Smart Tag.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Open NFC Settings'),
            ),
          ],
        ),
      );
      if (openSettings == true) {
        await _systemBridge.openNfcSettings();
      }
      return;
    }

    NfcTagScanResult? result;
    var dialogOpen = true;
    late BuildContext activeDialogContext;

    unawaited(
      _systemBridge.startNdefScan((scanResult) {
        result = scanResult;
        if (dialogOpen && activeDialogContext.mounted) {
          Navigator.of(activeDialogContext).pop();
        }
      }),
    );

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        activeDialogContext = dialogContext;
        return AlertDialog(
          key: const Key('nfc-scan-dialog'),
          title: const Text('Ready to scan Smart Tag'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.nfc, size: 48),
              SizedBox(height: 12),
              Text(
                'Hold an NDEF Smart Tag (text, link, Wi-Fi, or vCard) against the back of your phone.\n\nPayment cards and locked ISO tags are ignored for security.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
    dialogOpen = false;
    await _systemBridge.stopNdefScan();

    if (!mounted || result == null) return;
    if (result!.text == null || result!.text!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result!.errorMessage ??
                'Could not read an NDEF record from this tag.',
          ),
        ),
      );
      return;
    }

    final repo = _repository;
    if (repo is LocalItemRepository) {
      await repo.ensureSmartTagsFolder();
    }
    if (!mounted) return;
    final body = result!.text!.trim();
    await _openEditor(
      null,
      null,
      body.isEmpty ? 'NFC Smart Tag scanned' : body,
    );
  }

  void _showNotePhotoDialog(LocalPhoto photo) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBar(
              title: Text(photo.name, overflow: TextOverflow.ellipsis),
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
                child: Image.file(
                  File(photo.filePath),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('Photo preview unavailable.')),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmartTagsBanner(ThemeData theme) {
    final status = _nfcStatus;
    final subtitle = _nfcChecking || status == null
        ? 'Checking NFC availability…'
        : !status.supported
        ? 'NFC hardware was not detected on this device. Notes from Smart Tags synced from your phone remain editable here.'
        : !status.enabled
        ? 'NFC is turned off. Turn on NFC to scan non-payment Smart Tags into editable notes.'
        : 'Tap a non-payment NDEF Smart Tag to turn its text or link into an editable note.';

    return Card.outlined(
      key: const Key('smart-tags-nfc-banner'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.nfc, color: theme.colorScheme.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Smart Tags (NFC)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('nfc-status-refresh-btn'),
                  tooltip: 'Re-check NFC status',
                  onPressed: _nfcChecking ? null : _refreshNfcStatus,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: theme.textTheme.bodySmall),
            if (status != null && status.supported) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!status.enabled)
                    FilledButton.icon(
                      key: const Key('turn-on-nfc-btn'),
                      onPressed: () async {
                        await _systemBridge.openNfcSettings();
                        await _refreshNfcStatus();
                      },
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('Turn on NFC'),
                    )
                  else
                    FilledButton.icon(
                      key: const Key('scan-nfc-tag-button'),
                      onPressed: _scanSmartTag,
                      icon: const Icon(Icons.nfc, size: 18),
                      label: const Text('Scan Smart Tag'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCardPhotoAttachments(LocalItem item, ThemeData theme) {
    final attachments = _notePhotos[item.id] ?? const <LocalPhoto>[];
    if (attachments.isEmpty) return const SizedBox.shrink();
    final visible = attachments.take(4).toList(growable: false);
    final remaining = attachments.length - visible.length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final photo in visible)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  key: Key('note-card-thumb-${photo.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _showNotePhotoDialog(photo),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(photo.filePath),
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 44,
                        height: 44,
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined, size: 18),
                      ),
                    ),
                  ),
                ),
              ),
            if (remaining > 0)
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '+$remaining',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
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
                        _buildCardPhotoAttachments(item, theme),
                        if (_repository is LocalItemRepository) ...[
                          const SizedBox(height: 8),
                          Text(
                            _folders
                                    .where(
                                      (folder) => folder.id == item.folderId,
                                    )
                                    .map((folder) => folder.name)
                                    .firstOrNull ??
                                'Inbox',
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
                                      ? 'Conflict copy'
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
                                if (action == 'web' &&
                                    widget.viewInBrowser != null) {
                                  unawaited(
                                    widget.viewInBrowser!(
                                      WebSyncScope(
                                        kind: WebSyncScopeKind.singleNote,
                                        targetId: item.id,
                                        label: _webNoteLabel(item),
                                      ),
                                    ),
                                  );
                                }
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
                                if (widget.viewInBrowser != null &&
                                    _repository is LocalItemRepository &&
                                    !_folders.any(
                                      (f) =>
                                          f.id == item.folderId && f.isLocked,
                                    ))
                                  const PopupMenuItem(
                                    value: 'web',
                                    child: Text('View in browser'),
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
    widget.controller?.removeListener(_onWorkspaceControllerChanged);
    unawaited(_lockService.setSecureScreen(false));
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
            if (!_shellManaged) ...[
              _deviceTabs(),
              const SizedBox(height: 20),
              Text('Connected device', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 8),
            ],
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

  Widget _buildFolderTopicHierarchyBar(ThemeData theme) {
    if (_repository is! LocalItemRepository) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Folders', style: theme.textTheme.titleSmall),
            const Spacer(),
            TextButton.icon(
              key: Key(widget.todoMode ? 'todo-new-folder' : 'new-folder'),
              onPressed: () => _createCollection('folder'),
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('New folder'),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                key: Key(widget.todoMode ? 'todo-all-folders' : 'all-folders'),
                label: Text(widget.todoMode ? 'All to-do' : 'All notes'),
                selected: _folderFilter == null && _topicFilter == null,
                onSelected: (_) {
                  if (widget.controller != null) {
                    widget.controller!.selectFolder(null);
                  } else {
                    setState(() {
                      _folderFilter = null;
                      _topicFilter = null;
                    });
                    unawaited(_reload());
                  }
                },
              ),
              const SizedBox(width: 8),
              for (final folder in _folders) ...[
                InputChip(
                  key: Key(
                    widget.todoMode
                        ? 'todo-folder-${folder.id}'
                        : (folder.id == LocalItemRepository.smartTagsFolderId
                              ? 'folder-smart-tags'
                              : 'folder-${folder.id}'),
                  ),
                  avatar: folder.isLocked
                      ? Icon(
                          _isFolderUnlocked(folder.id)
                              ? Icons.lock_open_outlined
                              : Icons.lock_outline,
                          size: 16,
                        )
                      : (folder.id == LocalItemRepository.smartTagsFolderId
                            ? const Icon(Icons.nfc, size: 16)
                            : null),
                  label: Text(folder.name),
                  selected: _folderFilter == folder.id,
                  onPressed: () {
                    if (widget.controller != null) {
                      widget.controller!.selectFolder(folder.id);
                    } else {
                      setState(() {
                        _folderFilter = folder.id;
                        _topicFilter = null;
                      });
                      unawaited(_reload());
                    }
                  },
                  onDeleted: () => _collectionActions(folder),
                  deleteIcon: const Icon(Icons.more_horiz, size: 18),
                  deleteButtonTooltipMessage: 'Manage ${folder.name} folder',
                ),
                const SizedBox(width: 8),
              ],
              if (!widget.todoMode &&
                  !_folders.any(
                    (f) => f.id == LocalItemRepository.smartTagsFolderId,
                  )) ...[
                ChoiceChip(
                  key: const Key('folder-smart-tags'),
                  avatar: const Icon(Icons.nfc, size: 16),
                  label: const Text('Smart Tags'),
                  selected:
                      _folderFilter == LocalItemRepository.smartTagsFolderId,
                  onSelected: (_) => unawaited(_openSmartTagsFolder()),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final activeFolderId =
                _folderFilter ?? LocalItemRepository.inboxFolderId;
            final activeFolder = _folders
                .where((f) => f.id == activeFolderId)
                .firstOrNull;
            final folderLocked =
                activeFolder != null &&
                activeFolder.isLocked &&
                !_isFolderUnlocked(activeFolder.id);
            final visibleTopics = folderLocked
                ? const <PactCollection>[]
                : _topics
                      .where((t) => t.parentFolderId == activeFolderId)
                      .toList(growable: false);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Topics in ${activeFolder?.name ?? 'Inbox'}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const Spacer(),
                    TextButton.icon(
                      key: Key(
                        widget.todoMode ? 'todo-new-topic' : 'new-topic',
                      ),
                      onPressed: () => _createCollection(
                        'topic',
                        parentFolderId: activeFolderId,
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New topic'),
                    ),
                  ],
                ),
                if (folderLocked)
                  Text(
                    'Topics stay hidden while this folder is locked.',
                    style: theme.textTheme.bodySmall,
                  )
                else if (visibleTopics.isEmpty)
                  Text(
                    widget.todoMode
                        ? 'Add a topic (to-do name) inside this folder.'
                        : 'Add a topic inside this folder to group related notes.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final topic in visibleTopics) ...[
                          InputChip(
                            key: Key(
                              widget.todoMode
                                  ? 'todo-topic-${topic.id}'
                                  : 'topic-${topic.id}',
                            ),
                            label: Text('#${topic.name}'),
                            selected: _topicFilter == topic.id,
                            onPressed: () {
                              if (widget.controller != null) {
                                widget.controller!.selectTopicInFolder(
                                  activeFolderId,
                                  topic.id,
                                );
                              } else {
                                setState(() {
                                  _folderFilter = activeFolderId;
                                  _topicFilter = topic.id;
                                });
                                unawaited(_reload());
                              }
                            },
                            onDeleted: () => _collectionActions(topic),
                            deleteIcon: const Icon(Icons.more_horiz, size: 18),
                            deleteButtonTooltipMessage:
                                'Manage ${topic.name} topic',
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildLockedFolderGate(PactCollection folder, ThemeData theme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card.outlined(
            key: const Key('locked-folder-gate'),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 44,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${folder.name} is locked as private',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Notes and topics inside this folder stay hidden from All notes, Search, PACT Web, and peer sync until unlocked.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    key: const Key('unlock-folder-btn'),
                    onPressed: () =>
                        unawaited(_unlockFolderInteractive(folder)),
                    icon: const Icon(Icons.lock_open_outlined),
                    label: const Text('Unlock folder'),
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
  Widget build(BuildContext context) {
    if (_showPeer) return _buildPeerView(context);
    final theme = Theme.of(context);
    if (_isCurrentFolderLocked) {
      final lockedFolder =
          _activeFolderRecord ??
          _folders
              .where(
                (f) =>
                    f.id ==
                    (_topics
                            .where((t) => t.id == _topicFilter)
                            .firstOrNull
                            ?.parentFolderId ??
                        LocalItemRepository.inboxFolderId),
              )
              .firstOrNull;
      if (lockedFolder != null) {
        return _buildLockedFolderGate(lockedFolder, theme);
      }
    }
    final filteredItems = _items.where(_matchesCategory).toList();
    final standalonePhotos = widget.todoMode || _category != _NoteCategory.all
        ? const <LocalPhoto>[]
        : _photos
              .where(
                (p) => p.noteId == null && !_isFolderRecordLocked(p.folderId),
              )
              .toList(growable: false);
    final compactBottomPadding = _shellManaged ? 88.0 : 108.0;

    return Stack(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, 18, 20, compactBottomPadding),
              children: [
                if (widget.todoMode && _shellManaged)
                  _buildFolderTopicHierarchyBar(theme),
                if (_shellManaged && !widget.todoMode) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_canCaptureImage) ...[
                        FilledButton.icon(
                          key: const Key('scan-document'),
                          onPressed: _repository == null || _capturing
                              ? null
                              : () => _captureImage(mode: 'scan'),
                          icon: const Icon(Icons.document_scanner_outlined),
                          label: Text(
                            _capturing ? 'Scanning…' : 'Scan document',
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const Key('take-photo'),
                          onPressed: _repository == null || _capturing
                              ? null
                              : () => _captureImage(mode: 'photo'),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Take photo'),
                        ),
                      ],
                      TextButton.icon(
                        key: const Key('open-files-shell'),
                        onPressed: _repository == null ? null : _openFiles,
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('Open files'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (!_shellManaged) ...[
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
                                    ? (widget.todoMode ? 'To-Do' : 'Your notes')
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
                            if (filteredItems.isNotEmpty) ...[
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
                    widget.todoMode
                        ? 'Track checklists by folder and topic. Mark done on any line.'
                        : 'Capture locally. Folders and topics help you find notes.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildFolderTopicHierarchyBar(theme),
                  TextField(
                    controller: _search,
                    key: const Key('inbox-search'),
                    onChanged: (value) {
                      setState(() {});
                      _queueSearch(value);
                    },
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: widget.todoMode
                          ? 'Search to-do lists…'
                          : 'Search notes and code…',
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
                        label: Text(
                          'All (${filteredItems.length + standalonePhotos.length})',
                        ),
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
                      if (!widget.todoMode) ...[
                        FilterChip(
                          label: const Text('Photos'),
                          avatar: const Icon(
                            Icons.photo_library_outlined,
                            size: 17,
                          ),
                          selected: _category == _NoteCategory.photos,
                          onSelected: (selected) => setState(
                            () => _category = selected
                                ? _NoteCategory.photos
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
                      ],
                      ActionChip(
                        key: const Key('open-files'),
                        onPressed: _repository == null ? null : _openFiles,
                        avatar: const Icon(Icons.file_open_outlined, size: 17),
                        label: const Text('Open files'),
                      ),
                      if (_canCaptureImage && !widget.todoMode)
                        ActionChip(
                          key: const Key('capture-image'),
                          onPressed: _repository == null || _capturing
                              ? null
                              : _captureImage,
                          avatar: const Icon(
                            Icons.camera_alt_outlined,
                            size: 17,
                          ),
                          label: Text(_capturing ? 'Checking…' : 'Camera'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (_folderFilter == LocalItemRepository.smartTagsFolderId &&
                    _repository is LocalItemRepository) ...[
                  _buildSmartTagsBanner(theme),
                  const SizedBox(height: 10),
                ],
                if (_isViewingUnlockedPrivateFolder) ...[
                  Card.outlined(
                    key: const Key('unlocked-private-banner'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_open_outlined,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Private folder unlocked · Re-locks automatically when you leave or switch apps.',
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('lock-folder-now-btn'),
                            onPressed: () => _lockFolderNow(_folderFilter),
                            icon: const Icon(Icons.lock_outline, size: 17),
                            label: const Text('Lock now'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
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
                else if (filteredItems.isEmpty && standalonePhotos.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Icon(
                          widget.todoMode
                              ? Icons.checklist_outlined
                              : _category == _NoteCategory.photos
                              ? Icons.photo_library_outlined
                              : Icons.note_alt_outlined,
                          size: 40,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _search.text.isNotEmpty
                              ? (widget.todoMode
                                    ? 'No to-do lists match this search.'
                                    : 'No notes match this search.')
                              : widget.todoMode
                              ? 'No to-do lists yet. Tap New To-Do to create one.'
                              : _category == _NoteCategory.photos
                              ? 'No notes with photos yet. Open any note and tap Attach photo (private photos are excluded).'
                              : _category != _NoteCategory.all
                              ? 'No notes in this filter.'
                              : _shellManaged
                              ? 'Nothing saved yet. Tap New Note to capture.'
                              : 'Nothing saved yet. Tap New Note below to capture.',
                          textAlign: TextAlign.center,
                        ),
                        if (widget.todoMode) ...[
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            key: const Key('todo-empty-new-btn'),
                            onPressed: _openEditor,
                            icon: const Icon(Icons.add),
                            label: const Text('New To-Do'),
                          ),
                        ] else if (_search.text.isEmpty &&
                            _category == _NoteCategory.all &&
                            _showStarterGuide) ...[
                          const SizedBox(height: 20),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Card.outlined(
                              key: const Key('inbox-starter-guide'),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          'Quick 3-step start',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          tooltip: 'Dismiss guide',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => setState(
                                            () => _showStarterGuide = false,
                                          ),
                                          icon: const Icon(
                                            Icons.close,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Text(
                                      '1. Capture: tap New Note or Paste clipboard.',
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      '2. Organize: sort notes into Folders & #Topics.',
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      '3. View anywhere: open Devices → PACT Web to read chosen notes on any browser.',
                                    ),
                                    const SizedBox(height: 12),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: OutlinedButton.icon(
                                        key: const Key(
                                          'inbox-load-demo-notes-btn',
                                        ),
                                        onPressed: _pasting
                                            ? null
                                            : _loadSampleDemoNotes,
                                        icon: const Icon(
                                          Icons.auto_awesome_outlined,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Load sample demo notes',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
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
                                : (widget.todoMode
                                      ? 'PINNED & RECENT TO-DO'
                                      : 'PINNED & RECENT NOTES'),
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
                          for (final photo in standalonePhotos)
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
        if (!_shellManaged) _buildFloatingCaptureCapsule(theme),
      ],
    );
  }
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _locked = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('New folder'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(hintText: 'Name this folder'),
                onSubmitted: (value) =>
                    Navigator.pop(context, (name: value, isLocked: _locked)),
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lock folder as private',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Requires authentication to open. Stays hidden from All notes and never syncs.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    key: const Key('new-folder-lock-switch'),
                    value: _locked,
                    onChanged: (value) => setState(() => _locked = value),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            name: _controller.text,
            isLocked: _locked,
          )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _FolderPasscodeDialog extends StatefulWidget {
  const _FolderPasscodeDialog({
    required this.title,
    required this.hint,
    required this.actionLabel,
    required this.confirm,
  });

  final String title;
  final String hint;
  final String actionLabel;
  final bool confirm;

  @override
  State<_FolderPasscodeDialog> createState() => _FolderPasscodeDialogState();
}

class _FolderPasscodeDialogState extends State<_FolderPasscodeDialog> {
  final TextEditingController _first = TextEditingController();
  final TextEditingController _second = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('folder-passcode-field'),
                controller: _first,
                autofocus: true,
                obscureText: true,
                decoration: InputDecoration(labelText: widget.hint),
              ),
              if (widget.confirm) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('folder-passcode-confirm-field'),
                  controller: _second,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm passcode',
                  ),
                ),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('folder-passcode-submit'),
          onPressed: () {
            final pass = _first.text.trim();
            if (pass.length < 4) {
              setState(() => _validationError = 'Use at least 4 characters.');
              return;
            }
            if (widget.confirm && pass != _second.text.trim()) {
              setState(() => _validationError = 'Passcodes do not match.');
              return;
            }
            Navigator.pop(context, pass);
          },
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
