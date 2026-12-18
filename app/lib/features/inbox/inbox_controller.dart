import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

enum InboxFilterView { all, pinned, photos, code, peer }

/// Coordinates Notes or To-Do filters, folder->topic hierarchy, private folder locks,
/// layout mode, and counts between the collapsible workspace sidebar and [InboxPanel].
class InboxWorkspaceController extends ChangeNotifier {
  InboxWorkspaceController({this.todoMode = false});

  final bool todoMode;
  InboxFilterView _view = InboxFilterView.all;
  String? _folderId;
  String? _topicId;
  String _searchQuery = '';
  bool _grid = false;

  bool _ready = false;
  bool _pasting = false;
  bool _supportsCollections = false;
  int _totalNotesCount = 0;
  int _pinnedCount = 0;
  int _photosCount = 0;
  int _todoCount = 0;
  int _visibleCount = 0;
  List<PactCollection> _folders = const [];
  List<PactCollection> _topics = const [];
  final Set<String> _unlockedFolderIds = <String>{};

  VoidCallback? onNewNote;
  VoidCallback? onQuickPaste;
  VoidCallback? onOpenFiles;
  VoidCallback? onCreateFolder;
  VoidCallback? onCreateTopic;
  ValueChanged<PactCollection>? onAddTopicInFolder;
  ValueChanged<PactCollection>? onToggleFolderLock;
  ValueChanged<PactCollection>? onUnlockFolder;
  ValueChanged<PactCollection>? onCollectionActions;

  InboxFilterView get view => _view;
  String? get folderId => _folderId;
  String? get topicId => _topicId;
  String get searchQuery => _searchQuery;
  bool get grid => _grid;
  bool get ready => _ready;
  bool get pasting => _pasting;
  bool get supportsCollections => _supportsCollections;
  int get totalNotesCount => _totalNotesCount;
  int get pinnedCount => _pinnedCount;
  int get photosCount => _photosCount;
  int get todoCount => _todoCount;
  int get visibleCount => _visibleCount;
  List<PactCollection> get folders => _folders;
  List<PactCollection> get topics => _topics;
  Set<String> get unlockedFolderIds => Set.unmodifiable(_unlockedFolderIds);

  bool isFolderUnlocked(String folderId) =>
      _unlockedFolderIds.contains(folderId);

  PactCollection? get activeFolder => _folderId == null
      ? null
      : _folders.where((f) => f.id == _folderId).firstOrNull;

  bool get isActiveFolderLocked {
    final folder = activeFolder;
    return folder != null && folder.isLocked && !isFolderUnlocked(folder.id);
  }

  List<PactCollection> topicsForFolder(String folderId) => _topics
      .where(
        (topic) =>
            (topic.parentFolderId ?? LocalItemRepository.inboxFolderId) ==
            folderId,
      )
      .toList(growable: false);

  bool get isNotesViewSelected =>
      _view != InboxFilterView.peer && _folderId == null && _topicId == null;

  String get scopeTitle {
    if (_view == InboxFilterView.peer) return 'Connected device';
    if (_view == InboxFilterView.photos) return 'Photos';
    if (_folderId != null && _topicId != null) {
      final fName = _folders
          .where((folder) => folder.id == _folderId)
          .map((folder) => folder.name)
          .firstOrNull;
      final tName = _topics
          .where((topic) => topic.id == _topicId)
          .map((topic) => topic.name)
          .firstOrNull;
      if (fName != null && tName != null) return '$fName › $tName';
    }
    if (_folderId != null) {
      final name = _folders
          .where((folder) => folder.id == _folderId)
          .map((folder) => folder.name)
          .firstOrNull;
      return name == null ? 'Folder' : 'Folder · $name';
    }
    if (_topicId != null) {
      final name = _topics
          .where((topic) => topic.id == _topicId)
          .map((topic) => topic.name)
          .firstOrNull;
      return name ?? 'Topic';
    }
    return switch (_view) {
      InboxFilterView.all => todoMode ? 'To-Do' : 'All notes',
      InboxFilterView.pinned => todoMode ? 'Pinned to-do' : 'Pinned notes',
      InboxFilterView.code => '#code notes',
      InboxFilterView.photos => 'Photos',
      InboxFilterView.peer => 'Connected device',
    };
  }

  void selectView(InboxFilterView view) {
    if (_view == view && _folderId == null && _topicId == null) return;
    _view = view;
    _folderId = null;
    _topicId = null;
    _unlockedFolderIds.clear();
    notifyListeners();
  }

  void selectFolder(String? folderId) {
    if (_view == InboxFilterView.all &&
        _folderId == folderId &&
        _topicId == null) {
      return;
    }
    if (_folderId != folderId) {
      _unlockedFolderIds.removeWhere((id) => id != folderId);
    }
    _view = InboxFilterView.all;
    _folderId = folderId;
    _topicId = null;
    notifyListeners();
  }

  void selectTopicInFolder(String folderId, String topicId) {
    if (_view == InboxFilterView.all &&
        _folderId == folderId &&
        _topicId == topicId) {
      return;
    }
    if (_folderId != folderId) {
      _unlockedFolderIds.removeWhere((id) => id != folderId);
    }
    _view = InboxFilterView.all;
    _folderId = folderId;
    _topicId = topicId;
    notifyListeners();
  }

  void selectTopic(String? topicId) {
    if (_view == InboxFilterView.all &&
        _topicId == topicId &&
        _folderId == null) {
      return;
    }
    _view = InboxFilterView.all;
    _folderId = null;
    _topicId = topicId;
    notifyListeners();
  }

  void markFolderUnlocked(String folderId) {
    if (_unlockedFolderIds.add(folderId)) {
      notifyListeners();
    }
  }

  bool lockAllFolders() {
    if (_unlockedFolderIds.isEmpty) return false;
    _unlockedFolderIds.clear();
    notifyListeners();
    return true;
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void toggleGrid() {
    _grid = !_grid;
    notifyListeners();
  }

  void updateSnapshot({
    required bool ready,
    required bool pasting,
    required bool supportsCollections,
    required int totalNotesCount,
    required int pinnedCount,
    required int photosCount,
    int todoCount = 0,
    required int visibleCount,
    required List<PactCollection> folders,
    required List<PactCollection> topics,
    String? folderId,
    String? topicId,
  }) {
    _ready = ready;
    _pasting = pasting;
    _supportsCollections = supportsCollections;
    _totalNotesCount = totalNotesCount;
    _pinnedCount = pinnedCount;
    _photosCount = photosCount;
    _todoCount = todoCount;
    _visibleCount = visibleCount;
    _folders = folders;
    _topics = topics;
    _folderId = folderId;
    _topicId = topicId;
    notifyListeners();
  }
}
