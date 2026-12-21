import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/pact_app.dart';
import '../devices/lan_diagnostic_panel.dart';
import '../help/pact_help_panel.dart';
import '../../settings/pact_achievements.dart';
import '../inbox/folder_lock_service.dart';
import '../inbox/inbox_controller.dart';
import '../inbox/inbox_panel.dart';
import '../inbox/note_editor_page.dart';
import '../inbox/note_title.dart';
import '../inbox/sample_workspace.dart';
import '../inbox/recycle_bin_panel.dart';
import '../inbox/system_bridge.dart';
import '../inbox/txt_file_service.dart';
import '../settings/settings_panel.dart';
import '../../settings/appearance_settings.dart';
import '../../data/local_item_repository.dart';
import '../../sync/noise_lan_node.dart';
import '../../sync/web_sync_controller.dart';
import '../../sync/web_relay_client.dart';
import '../../sync/web_relay_scope_loader.dart';
import '../../sync/incoming_web_links.dart';

typedef _NavSnapshot = ({
  PactSection section,
  InboxFilterView view,
  String? folderId,
  String? topicId,
});

enum PactSection { inbox, todo, bin, devices, settings, help }

extension _PactSectionMeta on PactSection {
  String get label => switch (this) {
    PactSection.inbox => 'Notes',
    PactSection.todo => 'To-Do',
    PactSection.bin => 'Recycle Bin',
    PactSection.devices => 'Devices & Web Sync',
    PactSection.settings => 'Settings',
    PactSection.help => 'Help',
  };

  IconData get icon => switch (this) {
    PactSection.inbox => Icons.inbox_outlined,
    PactSection.todo => Icons.checklist_outlined,
    PactSection.bin => Icons.delete_outline,
    PactSection.devices => Icons.devices_outlined,
    PactSection.settings => Icons.settings_outlined,
    PactSection.help => Icons.help_outline,
  };

  IconData get selectedIcon => switch (this) {
    PactSection.inbox => Icons.inbox,
    PactSection.todo => Icons.checklist,
    PactSection.bin => Icons.delete,
    PactSection.devices => Icons.devices,
    PactSection.settings => Icons.settings,
    PactSection.help => Icons.help,
  };
}

class PactShell extends StatefulWidget {
  const PactShell({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
    this.incomingTextFiles,
    this.incomingWebLinks,
    this.folderLock,
    this.enableFirstRunTour = false,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;
  final IncomingTextFiles? incomingTextFiles;
  final IncomingWebLinks? incomingWebLinks;
  final FolderLockService? folderLock;
  final bool enableFirstRunTour;

  @override
  State<PactShell> createState() => _PactShellState();
}

class _PactShellState extends State<PactShell> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final InboxWorkspaceController _inboxController = InboxWorkspaceController();
  final InboxWorkspaceController _todoController = InboxWorkspaceController(
    todoMode: true,
  );
  final TextEditingController _searchController = TextEditingController();
  final DevicesBackController _devicesBackController = DevicesBackController();
  final List<_NavSnapshot> _backStack = [];

  PactSection selectedSection = PactSection.inbox;
  bool _sidebarCollapsed = false;
  bool _foldersExpanded = false;
  bool _spacesExpanded = false;
  final Set<String> _expandedFolderIds = <String>{};
  Future<ItemStore>? _storeFuture;
  Future<NoiseLanNode>? _nodeFuture;
  IncomingTextFiles? _incomingTextFiles;
  IncomingWebLinks? _incomingWebLinks;
  bool _openingExternalText = false;
  bool _externalTextArrivedWhileOpening = false;
  bool _openingWebLink = false;
  bool _webLinkArrivedWhileOpening = false;
  bool _showingProposalDialog = false;
  bool _tourOpening = false;
  bool _firstRunPrompted = false;
  PactGuideTopic? _helpInitialTopic;
  int _inboxRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.appearance.addListener(_maybeShowFirstRunTour);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeShowFirstRunTour(),
    );
    _wireWebSyncCallbacks();
    WebSyncController.instance.addListener(_onWebSyncChanged);
    _incomingTextFiles =
        widget.incomingTextFiles ??
        (Platform.isAndroid ? AndroidTextIntentService() : null);
    _incomingTextFiles?.listen(() {
      if (_openingExternalText) {
        _externalTextArrivedWhileOpening = true;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_drainExternalText());
        });
      }
    });
    _incomingWebLinks =
        widget.incomingWebLinks ??
        (Platform.isAndroid ? AndroidWebLinkService() : null);
    _incomingWebLinks?.listen(() {
      if (_openingWebLink) {
        _webLinkArrivedWhileOpening = true;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_drainWebLinks());
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_drainExternalText());
      if (mounted) unawaited(_drainWebLinks());
    });
  }

  Future<void> _drainWebLinks() async {
    final incoming = _incomingWebLinks;
    if (incoming == null || _openingWebLink || !mounted) return;
    _openingWebLink = true;
    try {
      while (mounted) {
        final link = await incoming.takePending();
        if (link == null || !mounted) break;
        WebSyncController.instance.requestConnection(link);
        if (selectedSection != PactSection.devices) {
          _pushBackHistory();
          if (selectedSection == PactSection.inbox) {
            _inboxController.lockAllFolders();
          }
          setState(() => selectedSection = PactSection.devices);
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open the browser request. Enter its code in Devices.',
            ),
          ),
        );
      }
    } finally {
      _openingWebLink = false;
      if (_webLinkArrivedWhileOpening && mounted) {
        _webLinkArrivedWhileOpening = false;
        unawaited(_drainWebLinks());
      }
    }
  }

  Future<void> _viewInBrowser(WebSyncScope scope) async {
    String input = '';
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('View ${scope.label} in browser'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Open PACT Web on your computer and enter its 6-character code here. You will review the safety code and access before sharing.',
            ),
            const SizedBox(height: 12),
            InkWell(
              key: const Key('dialog-pact-web-url-box'),
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                unawaited(
                  Clipboard.setData(
                    const ClipboardData(text: WebRelayClient.defaultOrigin),
                  ),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied PACT Web URL.')),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(dialogContext)
                      .colorScheme
                      .surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        WebRelayClient.defaultOrigin,
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(fontFamily: 'monospace'),
                      ),
                    ),
                    IconButton(
                      key: const Key('dialog-pact-web-copy-url'),
                      tooltip: 'Copy PACT Web URL',
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            const ClipboardData(
                              text: WebRelayClient.defaultOrigin,
                            ),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied PACT Web URL.')),
                        );
                      },
                      icon: const Icon(Icons.copy_outlined, size: 18),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => unawaited(
                    PlatformSystemBridge().openHttpsUrl(
                      WebRelayClient.defaultOrigin,
                    ),
                  ),
                  icon: const Icon(Icons.open_in_browser, size: 16),
                  label: const Text('Open'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(
                    PlatformSystemBridge().shareText(
                      WebRelayClient.defaultOrigin,
                    ),
                  ),
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: const Text('Share'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('note-web-code-field'),
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Browser code or QR link',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => input = value,
              onSubmitted: (_) => Navigator.pop(dialogContext, input.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, input.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted || code == null) return;
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter the code shown in PACT Web.')),
      );
      return;
    }
    WebSyncController.instance.requestConnection(code, preferredScope: scope);
    if (selectedSection != PactSection.devices) {
      _pushBackHistory();
      if (selectedSection == PactSection.inbox) {
        _inboxController.lockAllFolders();
      }
      setState(() => selectedSection = PactSection.devices);
    }
  }

  Future<void> _loadSampleWorkspace() async {
    try {
      final store = await _openStore();
      final added = await SampleWorkspace.load(store);
      if (!mounted) return;
      setState(() {
        selectedSection = PactSection.inbox;
        _inboxRevision++;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? 'Sample notes are already here.'
                : 'Added $added fake sample notes in PACT Samples.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not add sample notes. Check storage and retry.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _drainExternalText() async {
    final incoming = _incomingTextFiles;
    if (incoming == null || _openingExternalText || !mounted) return;
    _openingExternalText = true;
    try {
      while (mounted) {
        final document = await incoming.takePending();
        if (document == null || !mounted) break;
        final repository = await _openStore();
        if (!mounted) break;
        if (selectedSection != PactSection.inbox) {
          _pushBackHistory();
          setState(() => selectedSection = PactSection.inbox);
        }
        final saved = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => NoteEditorPage(
              repository: repository,
              appearance: widget.appearance,
              txtFiles: widget.txtFiles ?? const NativeTxtFileService(),
              initialText: document.body,
              fileName: document.name,
            ),
          ),
        );
        if (saved == true && mounted) {
          setState(() => _inboxRevision++);
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open text file: $error')),
        );
      }
    } finally {
      _openingExternalText = false;
      if (_externalTextArrivedWhileOpening && mounted) {
        _externalTextArrivedWhileOpening = false;
        unawaited(_drainExternalText());
      }
    }
  }

  Future<ItemStore> _openStore() async {
    final pending = _storeFuture ??=
        widget.openRepository?.call() ?? LocalItemRepository.openDefault();
    try {
      return await pending;
    } catch (_) {
      if (identical(_storeFuture, pending)) _storeFuture = null;
      rethrow;
    }
  }

  Future<NoiseLanNode> _openNode() async {
    final pending = _nodeFuture ??= () async {
      final store = await _openStore();
      if (store is! LocalItemRepository) {
        throw StateError('Secure sync needs the local PACT database.');
      }
      return NoiseLanNode.open(store);
    }();
    try {
      return await pending;
    } catch (_) {
      if (identical(_nodeFuture, pending)) _nodeFuture = null;
      rethrow;
    }
  }

  InboxWorkspaceController get _activeWorkspaceController =>
      selectedSection == PactSection.todo ? _todoController : _inboxController;

  _NavSnapshot get _currentSnapshot => (
    section: selectedSection,
    view: _activeWorkspaceController.view,
    folderId: _activeWorkspaceController.folderId,
    topicId: _activeWorkspaceController.topicId,
  );

  void _pushBackHistory() {
    final current = _currentSnapshot;
    if (_backStack.isNotEmpty && _backStack.last == current) return;
    if (_backStack.length >= 32) _backStack.removeAt(0);
    _backStack.add(current);
  }

  void _applySnapshot(_NavSnapshot target) {
    if (target.section != PactSection.inbox &&
        selectedSection == PactSection.inbox) {
      _inboxController.lockAllFolders();
    }
    if (target.section != PactSection.todo &&
        selectedSection == PactSection.todo) {
      _todoController.lockAllFolders();
    }
    setState(() => selectedSection = target.section);
    if (target.section != PactSection.inbox &&
        target.section != PactSection.todo) {
      return;
    }
    final ctrl = target.section == PactSection.todo
        ? _todoController
        : _inboxController;
    _searchController.text = ctrl.searchQuery;
    if (target.topicId != null && target.folderId != null) {
      ctrl.selectTopicInFolder(target.folderId!, target.topicId!);
    } else if (target.topicId != null) {
      ctrl.selectTopic(target.topicId);
    } else if (target.folderId != null) {
      ctrl.selectFolder(target.folderId);
    } else {
      ctrl.selectView(target.view);
    }
  }

  bool get _canExitDirectly =>
      _backStack.isEmpty &&
      selectedSection == PactSection.inbox &&
      _inboxController.view == InboxFilterView.all &&
      _inboxController.folderId == null &&
      _inboxController.topicId == null &&
      _searchController.text.isEmpty &&
      _scaffoldKey.currentState?.isDrawerOpen != true;

  void _handleBackPop(bool didPop, Object? result) {
    if (didPop) return;
    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      _scaffoldKey.currentState!.closeDrawer();
      return;
    }
    if (selectedSection == PactSection.devices &&
        _devicesBackController.handleBack()) {
      return;
    }
    final inListSpace =
        selectedSection == PactSection.inbox ||
        selectedSection == PactSection.todo;
    if (inListSpace &&
        (_searchController.text.isNotEmpty ||
            _activeWorkspaceController.searchQuery.isNotEmpty)) {
      _searchController.clear();
      _activeWorkspaceController.setSearchQuery('');
      return;
    }
    final current = _currentSnapshot;
    while (_backStack.isNotEmpty) {
      final previous = _backStack.removeLast();
      if (previous != current) {
        _applySnapshot(previous);
        return;
      }
    }
    if (inListSpace &&
        _activeWorkspaceController.topicId != null &&
        _activeWorkspaceController.folderId != null) {
      _activeWorkspaceController.selectFolder(
        _activeWorkspaceController.folderId,
      );
      return;
    }
    if (selectedSection == PactSection.todo &&
        (_todoController.folderId != null || _todoController.topicId != null)) {
      _todoController.selectView(InboxFilterView.all);
      return;
    }
    if (selectedSection != PactSection.inbox ||
        _inboxController.view != InboxFilterView.all ||
        _inboxController.folderId != null ||
        _inboxController.topicId != null) {
      if (selectedSection == PactSection.inbox) {
        _inboxController.selectView(InboxFilterView.all);
      } else {
        _inboxController.lockAllFolders();
        _todoController.lockAllFolders();
        setState(() => selectedSection = PactSection.inbox);
        _searchController.text = _inboxController.searchQuery;
        _inboxController.selectView(InboxFilterView.all);
      }
    }
  }

  void _selectSection(PactSection section) {
    if (selectedSection != section) {
      _pushBackHistory();
      if (selectedSection == PactSection.inbox &&
          section != PactSection.inbox) {
        _inboxController.lockAllFolders();
      }
      if (selectedSection == PactSection.todo && section != PactSection.todo) {
        _todoController.lockAllFolders();
      }
      setState(() => selectedSection = section);
      if (section == PactSection.help) {
        unawaited(PactAchievements.instance.unlock(PactAchievement.readHelp));
      }
      if (section == PactSection.todo) {
        _searchController.text = _todoController.searchQuery;
      } else if (section == PactSection.inbox) {
        _searchController.text = _inboxController.searchQuery;
      }
    }
    _closeDrawerIfOpen();
  }

  /// Taps on the PACT mark return to All notes with no folder, topic or search.
  void _goHome() {
    _selectInboxView(InboxFilterView.all);
    if (_searchController.text.isNotEmpty ||
        _inboxController.searchQuery.isNotEmpty) {
      _searchController.clear();
      _inboxController.setSearchQuery('');
    }
  }

  void _selectInboxView(InboxFilterView view) {
    if (selectedSection != PactSection.inbox ||
        _inboxController.view != view ||
        _inboxController.folderId != null ||
        _inboxController.topicId != null) {
      _pushBackHistory();
    }
    _inboxController.selectView(view);
    if (selectedSection != PactSection.inbox) {
      _todoController.lockAllFolders();
      setState(() => selectedSection = PactSection.inbox);
      _searchController.text = _inboxController.searchQuery;
    }
    _closeDrawerIfOpen();
  }

  void _selectInboxFolder(String? folderId) {
    final targetSection = selectedSection == PactSection.todo
        ? PactSection.todo
        : PactSection.inbox;
    final ctrl = targetSection == PactSection.todo
        ? _todoController
        : _inboxController;
    if (selectedSection != targetSection ||
        ctrl.folderId != folderId ||
        ctrl.topicId != null) {
      _pushBackHistory();
    }
    ctrl.selectFolder(folderId);
    if (folderId != null) {
      setState(() => _foldersExpanded = true);
    }
    if (selectedSection != targetSection) {
      setState(() => selectedSection = targetSection);
      _searchController.text = ctrl.searchQuery;
    }
    _closeDrawerIfOpen();
  }

  void _selectInboxTopicInFolder(String folderId, String topicId) {
    final targetSection = selectedSection == PactSection.todo
        ? PactSection.todo
        : PactSection.inbox;
    final ctrl = targetSection == PactSection.todo
        ? _todoController
        : _inboxController;
    if (selectedSection != targetSection ||
        ctrl.folderId != folderId ||
        ctrl.topicId != topicId) {
      _pushBackHistory();
    }
    ctrl.selectTopicInFolder(folderId, topicId);
    setState(() {
      _foldersExpanded = true;
      _expandedFolderIds.add(folderId);
    });
    if (selectedSection != targetSection) {
      setState(() => selectedSection = targetSection);
      _searchController.text = ctrl.searchQuery;
    }
    _closeDrawerIfOpen();
  }

  void _triggerInboxAction(VoidCallback? Function() pickAction) {
    _closeDrawerIfOpen();
    if (selectedSection == PactSection.inbox ||
        selectedSection == PactSection.todo) {
      pickAction()?.call();
      return;
    }
    _pushBackHistory();
    setState(() => selectedSection = PactSection.inbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      pickAction()?.call();
    });
  }

  void _triggerTopicInFolder(PactCollection folder) => _triggerInboxAction(() {
    final ctrl = _activeWorkspaceController;
    final handler = ctrl.onAddTopicInFolder;
    if (handler != null) {
      return () => handler(folder);
    }
    return ctrl.onCreateTopic;
  });

  void _closeDrawerIfOpen() {
    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      _scaffoldKey.currentState!.closeDrawer();
    }
  }

  void _wireWebSyncCallbacks() {
    final web = WebSyncController.instance;
    web.onRefreshRequested = (session) async {
      final store = await _openStore();
      if (store is! LocalItemRepository) return;
      final notes = await loadScopedWebNotes(store, session.scope);
      final updated = await web.relayClient.approveAndSend(
        prepared: session.prepared,
        scope: session.scope,
        allowCopy: session.allowCopy,
        accessMode: session.accessMode,
        allowClipboard: session.allowClipboard,
        notes: notes,
        sendApprove: false,
        previouslySentIds: session.lastPushedIds,
      );
      session.syncedCount = updated.syncedCount;
      session.digest = updated.digest;
      session.verifiedAt = updated.verifiedAt;
      session.lastPushedIds = updated.lastPushedIds;
      web.notifyUpdated();
    };
    web.onClipboardPullRequested = (session) async {
      try {
        final data = await Clipboard.getData('text/plain');
        await web.relayClient.pushClipboardFrame(
          session.prepared,
          data?.text ?? '',
        );
      } catch (_) {}
    };
    web.onClipboardPushReceived = (session, text) async {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Copied ${text.length} characters from PACT Web. Paste anywhere.',
          ),
        ),
      );
    };
    web.onAdminProposal = (session, proposal) async {
      final summary = await _applyWebProposal(proposal);
      await _refreshAllActiveWebSessions();
      return summary;
    };
  }

  Future<String> _applyWebProposal(WebProposal proposal) async {
    final store = await _openStore();
    if (store is! LocalItemRepository) {
      throw StateError('Local PACT storage unavailable.');
    }
    var folderId = LocalItemRepository.inboxFolderId;
    final requestedFolder = proposal.folderName?.trim() ?? '';
    if (requestedFolder.isNotEmpty) {
      final existingFolders = await store.listCollections('folder');
      final existing = existingFolders
          .where((f) => f.name.toLowerCase() == requestedFolder.toLowerCase())
          .firstOrNull;
      if (existing != null) {
        if (existing.isLocked) {
          throw StateError(
            'Cannot modify locked private folders from PACT Web.',
          );
        }
        folderId = existing.id;
      } else {
        final createdFolder = await store.createCollection(
          'folder',
          requestedFolder,
        );
        folderId = createdFolder.id;
      }
    }

    late String notice;
    final requestedTitle = (proposal.title ?? '').trim();
    if (proposal.kind == 'folder_create') {
      notice = requestedFolder.isEmpty
          ? 'Folder verified on device.'
          : 'Folder "$requestedFolder" saved on device.';
    } else if (proposal.kind == 'note_edit' && proposal.noteId != null) {
      final existing = await store.activeTextNote(
        proposal.noteId!,
        includeLocked: false,
      );
      if (existing == null) {
        throw StateError('Target note is locked or missing.');
      }
      final body = proposal.body.trim().isEmpty && requestedTitle.isNotEmpty
          ? requestedTitle
          : proposal.body;
      if (body != existing.body) await store.updateText(existing.id, body);
      if (requestedTitle.isNotEmpty) {
        final topics = await store.listCollections('topic');
        final currentName = [
          for (final id in existing.topicIds)
            ...topics.where((t) => t.id == id).map((t) => t.name.trim()),
        ].join(' · ');
        if (currentName != requestedTitle) {
          final topicId = await _webNoteTopicId(
            store,
            requestedTitle,
            existing.folderId,
          );
          await store.setItemTopics(existing.id, [
            topicId,
            ...existing.topicIds.skip(1).where((id) => id != topicId).take(19),
          ]);
        }
      }
      notice = 'Note updated on device.';
    } else {
      final body = proposal.body.trim().isEmpty && requestedTitle.isNotEmpty
          ? requestedTitle
          : proposal.body;
      // Every note has a name, like notes written in the app.
      final topicId = await _webNoteTopicId(
        store,
        requestedTitle.isNotEmpty ? requestedTitle : defaultNoteTitle(body),
        folderId,
        reuseExisting: requestedTitle.isNotEmpty,
      );
      await store.createTextInFolder(body, folderId, topicIds: [topicId]);
      notice = requestedTitle.isNotEmpty
          ? 'Note "$requestedTitle" saved on device.'
          : 'New note saved on device.';
    }
    if (mounted) {
      setState(() => _inboxRevision++);
    }
    return notice;
  }

  /// The topic that names a note sent from PACT Web. An existing topic in the
  /// same folder is reused; a name taken elsewhere gets a " (2)" style suffix
  /// because topic names are unique across folders.
  Future<String> _webNoteTopicId(
    LocalItemRepository store,
    String name,
    String folderId, {
    bool reuseExisting = true,
  }) async {
    var clean = name.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
    if (clean.isEmpty) clean = defaultNoteTitle('');
    if (clean.length > 60) clean = clean.substring(0, 60).trim();
    final photoTopics = await store.photoNamedTopicIds();
    for (final topic
        in reuseExisting
            ? await store.listCollections('topic')
            : const <PactCollection>[]) {
      if (topic.name.trim().toLowerCase() == clean.toLowerCase() &&
          (topic.parentFolderId ?? LocalItemRepository.inboxFolderId) ==
              folderId &&
          !photoTopics.contains(topic.id)) {
        return topic.id;
      }
    }
    final available = await store.availableTopicName(clean);
    final created = await store.createCollection(
      'topic',
      available,
      parentFolderId: folderId,
    );
    return created.id;
  }

  Future<void> _refreshAllActiveWebSessions() async {
    final web = WebSyncController.instance;
    for (final session in List<WebActiveBrowserSession>.of(web.sessions)) {
      if (web.onRefreshRequested != null) {
        try {
          await web.onRefreshRequested!(session);
        } catch (_) {}
      }
    }
  }

  void _onWebSyncChanged() {
    if (!mounted) return;
    unawaited(_maybeShowNextProposal());
  }

  Future<void> _maybeShowNextProposal() async {
    final web = WebSyncController.instance;
    if (_showingProposalDialog || web.pendingProposals.isEmpty || !mounted) {
      return;
    }
    _showingProposalDialog = true;
    try {
      while (web.pendingProposals.isNotEmpty) {
        if (!mounted) break;
        final proposal = web.pendingProposals.first;
        final isEdit = proposal.kind == 'note_edit';
        final approved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            key: const Key('web-review-proposal-dialog'),
            title: Text(
              proposal.kind == 'folder_create'
                  ? 'Review folder from PACT Web'
                  : isEdit
                  ? 'Review edit from PACT Web'
                  : 'Review new note from PACT Web',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (proposal.title?.trim().isNotEmpty == true) ...[
                    Text(
                      'Note name: ${proposal.title!.trim()}',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (proposal.folderName?.trim().isNotEmpty == true) ...[
                    Text(
                      'Folder: ${proposal.folderName!.trim()}',
                      style: Theme.of(dialogContext).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (proposal.body.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(dialogContext)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SelectableText(proposal.body),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const Key('web-proposal-reject-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Reject'),
              ),
              FilledButton(
                key: const Key('web-proposal-save-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Save on device'),
              ),
            ],
          ),
        );
        web.dismissProposal(proposal.id);
        if (approved == true) {
          try {
            final msg = await _applyWebProposal(proposal);
            await _refreshAllActiveWebSessions();
            await web.notifyBrowserProposalResult(proposal.sid, msg);
          } catch (e) {
            await web.notifyBrowserProposalResult(
              proposal.sid,
              'Could not save: $e',
            );
          }
        } else {
          await web.notifyBrowserProposalResult(
            proposal.sid,
            'Proposal rejected on device.',
          );
        }
      }
    } finally {
      _showingProposalDialog = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _inboxController.lockAllFolders();
      _todoController.lockAllFolders();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.appearance.removeListener(_maybeShowFirstRunTour);
    final web = WebSyncController.instance;
    web.removeListener(_onWebSyncChanged);
    web.onRefreshRequested = null;
    web.onAdminProposal = null;
    web.onClipboardPullRequested = null;
    web.onClipboardPushReceived = null;
    _inboxController.dispose();
    _todoController.dispose();
    _searchController.dispose();
    _incomingTextFiles?.dispose();
    _incomingWebLinks?.dispose();
    final node = _nodeFuture;
    if (node != null) {
      unawaited(node.then((value) => value.close()).catchError((_) {}));
    }
    final pending = _storeFuture;
    if (pending != null && widget.openRepository == null) {
      unawaited(pending.then((store) => store.close()).catchError((_) {}));
    }
    super.dispose();
  }

  void _maybeShowFirstRunTour() {
    if (!mounted ||
        !widget.enableFirstRunTour ||
        !widget.appearance.loaded ||
        widget.appearance.settings.tourSeen ||
        _firstRunPrompted) {
      return;
    }
    _firstRunPrompted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openTour(firstRun: true));
    });
  }

  Future<void> _openTour({PactGuideTopic? topic, bool firstRun = false}) async {
    if (!mounted || _tourOpening) return;
    _tourOpening = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PactTourDialog(startAt: topic),
      );
      if (firstRun) {
        try {
          await widget.appearance.markTourSeen();
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Could not save tour progress. Help can replay it anytime.',
                ),
              ),
            );
          }
        }
      }
    } finally {
      _tourOpening = false;
    }
  }

  PactGuideTopic get _currentHelpTopic => switch (selectedSection) {
    PactSection.inbox => switch (_inboxController.view) {
      InboxFilterView.photos => PactGuideTopic.photos,
      InboxFilterView.peer => PactGuideTopic.devices,
      _ => PactGuideTopic.notes,
    },
    PactSection.todo => PactGuideTopic.todo,
    PactSection.bin => PactGuideTopic.bin,
    PactSection.devices => PactGuideTopic.devices,
    PactSection.settings || PactSection.help => PactGuideTopic.settings,
  };

  void _openContextHelp() {
    _helpInitialTopic = _currentHelpTopic;
    _selectSection(PactSection.help);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = PactThemePalette.resolve(theme);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        // Keep Devices mounted across navigation so pairing sessions stay alive.
        final content = IndexedStack(
          index: selectedSection == PactSection.devices ? 0 : 1,
          children: [
            LanDiagnosticPanel(
              openNode: _openNode,
              backController: _devicesBackController,
            ),
            switch (selectedSection) {
              PactSection.inbox => InboxPanel(
                key: ValueKey('inbox-$_inboxRevision'),
                controller: _inboxController,
                openRepository: _openStore,
                appearance: widget.appearance,
                txtFiles: widget.txtFiles,
                folderLock: widget.folderLock,
                openDevices: () => _selectSection(PactSection.devices),
                viewInBrowser: _viewInBrowser,
              ),
              PactSection.todo => InboxPanel(
                key: ValueKey('todo-$_inboxRevision'),
                todoMode: true,
                controller: _todoController,
                openRepository: _openStore,
                appearance: widget.appearance,
                txtFiles: widget.txtFiles,
                folderLock: widget.folderLock,
                openDevices: () => _selectSection(PactSection.devices),
                viewInBrowser: _viewInBrowser,
              ),
              PactSection.bin => RecycleBinPanel(openRepository: _openStore),
              PactSection.devices => const SizedBox.shrink(),
              PactSection.settings => SettingsPanel(
                appearance: widget.appearance,
                openRepository: _openStore,
                openDevices: () => _selectSection(PactSection.devices),
                openBin: () => _selectSection(PactSection.bin),
                loadSampleWorkspace: _loadSampleWorkspace,
              ),
              PactSection.help => PactHelpPanel(
                key: ValueKey(_helpInitialTopic),
                initialTopic: _helpInitialTopic,
                onStartTour: (topic) => unawaited(_openTour(topic: topic)),
              ),
            },
          ],
        );

        return AnimatedBuilder(
          animation: Listenable.merge([
            _inboxController,
            _todoController,
            WebSyncController.instance,
            _searchController,
          ]),
          builder: (context, _) {
            final inTodo = selectedSection == PactSection.todo;
            final activeCtrl = inTodo ? _todoController : _inboxController;
            final showNotesTools =
                (selectedSection == PactSection.inbox &&
                    _inboxController.view != InboxFilterView.peer) ||
                inTodo;
            final showMobileFab =
                !wide &&
                ((selectedSection == PactSection.inbox &&
                        _inboxController.view != InboxFilterView.peer &&
                        _inboxController.view != InboxFilterView.photos) ||
                    inTodo);

            Widget buildSidebar({required bool isDrawer}) => _PactSidebar(
              palette: palette,
              theme: theme,
              collapsed: isDrawer ? false : _sidebarCollapsed,
              isDrawer: isDrawer,
              selectedSection: selectedSection,
              inboxController: _inboxController,
              todoController: _todoController,
              liveWebCount: WebSyncController.instance.sessions.length,
              foldersExpanded: _foldersExpanded,
              spacesExpanded: _spacesExpanded,
              expandedFolderIds: _expandedFolderIds,
              onToggleFolders: () =>
                  setState(() => _foldersExpanded = !_foldersExpanded),
              onToggleSpaces: () =>
                  setState(() => _spacesExpanded = !_spacesExpanded),
              onToggleFolder: (id) => setState(() {
                if (!_expandedFolderIds.add(id)) _expandedFolderIds.remove(id);
              }),
              onToggleCollapse: () =>
                  setState(() => _sidebarCollapsed = !_sidebarCollapsed),
              onCloseDrawer: _closeDrawerIfOpen,
              onNewNote: () => _triggerInboxAction(() => activeCtrl.onNewNote),
              onQuickPaste: () =>
                  _triggerInboxAction(() => activeCtrl.onQuickPaste),
              onCreateFolder: () {
                setState(() => _foldersExpanded = true);
                _triggerInboxAction(() => activeCtrl.onCreateFolder);
              },
              onCreateTopicInFolder: (folder) {
                setState(() {
                  _foldersExpanded = true;
                  _expandedFolderIds.add(folder.id);
                });
                _triggerTopicInFolder(folder);
              },
              onCollectionActions: (collection) {
                _closeDrawerIfOpen();
                activeCtrl.onCollectionActions?.call(collection);
              },
              onSelectInboxView: _selectInboxView,
              onGoHome: _goHome,
              onSelectFolder: _selectInboxFolder,
              onSelectTopicInFolder: _selectInboxTopicInFolder,
              onSelectSection: (section) {
                if (section == PactSection.help) _helpInitialTopic = null;
                _selectSection(section);
              },
            );

            final mainWorkspace = Column(
              children: [
                _SlimTopBar(
                  palette: palette,
                  theme: theme,
                  wide: wide,
                  selectedSection: selectedSection,
                  inboxController: _inboxController,
                  todoController: _todoController,
                  searchController: _searchController,
                  liveWebCount: WebSyncController.instance.sessions.length,
                  onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
                  onOpenDevices: () => _selectSection(PactSection.devices),
                  onOpenHelp: _openContextHelp,
                  onSearchChanged: (value) =>
                      activeCtrl.setSearchQuery(value.trim()),
                ),
                if (!wide && showNotesTools)
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                    color: palette.bg,
                    child: _TopSearchField(
                      controller: _searchController,
                      onChanged: (value) =>
                          activeCtrl.setSearchQuery(value.trim()),
                    ),
                  ),
                Expanded(child: content),
              ],
            );

            return PopScope(
              canPop: _canExitDirectly,
              onPopInvokedWithResult: _handleBackPop,
              child: Scaffold(
                key: _scaffoldKey,
                backgroundColor: palette.bg,
                onDrawerChanged: (_) => setState(() {}),
                drawer: wide
                    ? null
                    : Drawer(
                        width: 276,
                        backgroundColor: palette.sidebar,
                        child: SafeArea(child: buildSidebar(isDrawer: true)),
                      ),
                body: SafeArea(
                  child: wide
                      ? Row(
                          children: [
                            buildSidebar(isDrawer: false),
                            VerticalDivider(width: 1, color: palette.border),
                            Expanded(child: mainWorkspace),
                          ],
                        )
                      : mainWorkspace,
                ),
                floatingActionButton: showMobileFab
                    ? FloatingActionButton.extended(
                        key: Key(inTodo ? 'new-todo' : 'new-note'),
                        onPressed: activeCtrl.ready
                            ? () => activeCtrl.onNewNote?.call()
                            : null,
                        backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent,
                        icon: const Icon(Icons.add),
                        label: Text(
                          inTodo ? 'New To-Do' : 'New Note',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      )
                    : null,
              ),
            );
          },
        );
      },
    );
  }
}

class _PactSidebar extends StatelessWidget {
  const _PactSidebar({
    required this.palette,
    required this.theme,
    required this.collapsed,
    required this.isDrawer,
    required this.selectedSection,
    required this.inboxController,
    required this.todoController,
    required this.liveWebCount,
    required this.foldersExpanded,
    required this.spacesExpanded,
    required this.expandedFolderIds,
    required this.onToggleFolders,
    required this.onToggleSpaces,
    required this.onToggleFolder,
    required this.onToggleCollapse,
    required this.onCloseDrawer,
    required this.onNewNote,
    required this.onQuickPaste,
    required this.onCreateFolder,
    required this.onCreateTopicInFolder,
    required this.onCollectionActions,
    required this.onSelectInboxView,
    required this.onGoHome,
    required this.onSelectFolder,
    required this.onSelectTopicInFolder,
    required this.onSelectSection,
  });

  final PactThemePalette palette;
  final ThemeData theme;
  final bool collapsed;
  final bool isDrawer;
  final PactSection selectedSection;
  final InboxWorkspaceController inboxController;
  final InboxWorkspaceController todoController;
  final int liveWebCount;
  final bool foldersExpanded;
  final bool spacesExpanded;
  final Set<String> expandedFolderIds;
  final VoidCallback onToggleFolders;
  final VoidCallback onToggleSpaces;
  final ValueChanged<String> onToggleFolder;
  final VoidCallback onToggleCollapse;
  final VoidCallback onCloseDrawer;
  final VoidCallback onNewNote;
  final VoidCallback onQuickPaste;
  final VoidCallback onCreateFolder;
  final ValueChanged<PactCollection> onCreateTopicInFolder;
  final ValueChanged<PactCollection> onCollectionActions;
  final ValueChanged<InboxFilterView> onSelectInboxView;
  final VoidCallback onGoHome;
  final ValueChanged<String?> onSelectFolder;
  final void Function(String folderId, String topicId) onSelectTopicInFolder;
  final ValueChanged<PactSection> onSelectSection;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final width = isDrawer ? 276.0 : (collapsed ? 66.0 : 262.0);
    final inInbox = selectedSection == PactSection.inbox;
    final inTodo = selectedSection == PactSection.todo;
    final activeController = inTodo ? todoController : inboxController;
    final ready = activeController.ready || (!inInbox && !inTodo);
    final attachPrimaryKeys = !isDrawer;

    return AnimatedContainer(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: width,
      color: palette.sidebar,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width,
          maxWidth: width,
          child: Column(
            children: [
              _buildHeader(collapsed),
              Divider(height: 1, color: palette.border),
              _buildComposeArea(collapsed, ready, attachPrimaryKeys),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                  children: [
                    if (!collapsed)
                      const _SidebarGroupHeader(title: 'NOTES')
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: palette.border),
                      ),
                    _SidebarNavRow(
                      key: attachPrimaryKeys
                          ? const Key('this-device-tab')
                          : null,
                      palette: palette,
                      collapsed: collapsed,
                      icon: Icons.inbox_outlined,
                      selectedIcon: Icons.inbox,
                      label: 'All notes',
                      count: inboxController.totalNotesCount > 0
                          ? '${inboxController.totalNotesCount}'
                          : null,
                      selected:
                          inInbox &&
                          inboxController.view == InboxFilterView.all &&
                          inboxController.folderId == null &&
                          inboxController.topicId == null,
                      onTap: () => onSelectInboxView(InboxFilterView.all),
                    ),
                    _SidebarNavRow(
                      key: attachPrimaryKeys
                          ? const Key('sidebar-view-pinned')
                          : null,
                      palette: palette,
                      collapsed: collapsed,
                      icon: Icons.push_pin_outlined,
                      selectedIcon: Icons.push_pin,
                      label: 'Pinned',
                      count: inboxController.pinnedCount > 0
                          ? '${inboxController.pinnedCount}'
                          : null,
                      selected:
                          inInbox &&
                          inboxController.view == InboxFilterView.pinned &&
                          inboxController.folderId == null &&
                          inboxController.topicId == null,
                      onTap: () => onSelectInboxView(InboxFilterView.pinned),
                    ),
                    _SidebarNavRow(
                      key: attachPrimaryKeys
                          ? const Key('sidebar-view-photos')
                          : null,
                      palette: palette,
                      collapsed: collapsed,
                      icon: Icons.photo_library_outlined,
                      selectedIcon: Icons.photo_library,
                      label: 'Photos',
                      count: inboxController.photosCount > 0
                          ? '${inboxController.photosCount}'
                          : null,
                      selected:
                          inInbox &&
                          inboxController.view == InboxFilterView.photos,
                      onTap: () => onSelectInboxView(InboxFilterView.photos),
                    ),
                    _SidebarNavRow(
                      key: attachPrimaryKeys
                          ? const Key('sidebar-view-code')
                          : null,
                      palette: palette,
                      collapsed: collapsed,
                      icon: Icons.code,
                      selectedIcon: Icons.code,
                      label: '#code',
                      selected:
                          inInbox &&
                          inboxController.view == InboxFilterView.code &&
                          inboxController.folderId == null &&
                          inboxController.topicId == null,
                      onTap: () => onSelectInboxView(InboxFilterView.code),
                    ),
                    _SidebarNavRow(
                      key: attachPrimaryKeys
                          ? const Key('connected-device-tab')
                          : null,
                      palette: palette,
                      collapsed: collapsed,
                      icon: Icons.phonelink_outlined,
                      selectedIcon: Icons.phonelink,
                      label: 'Connected device',
                      selected:
                          inInbox &&
                          inboxController.view == InboxFilterView.peer,
                      onTap: () => onSelectInboxView(InboxFilterView.peer),
                    ),
                    if (!collapsed && activeController.supportsCollections) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: palette.border),
                      ),
                      _SidebarGroupHeader(
                        title: inTodo ? 'TO-DO FOLDERS' : 'FOLDERS',
                        key: const Key('sidebar-folders-header'),
                        expanded: foldersExpanded,
                        onToggle: onToggleFolders,
                        trailingKey: attachPrimaryKeys
                            ? const Key('new-folder')
                            : null,
                        trailingTooltip: 'New folder',
                        onTrailingTap: onCreateFolder,
                      ),
                      if (foldersExpanded)
                        for (final folder in activeController.folders) ...[
                          _SidebarNavRow(
                            key: attachPrimaryKeys
                                ? (folder.id ==
                                          LocalItemRepository.smartTagsFolderId
                                      ? const Key('folder-smart-tags')
                                      : Key('folder-${folder.id}'))
                                : null,
                            palette: palette,
                            collapsed: false,
                            icon: folder.isLocked
                                ? (activeController.isFolderUnlocked(folder.id)
                                      ? Icons.lock_open_outlined
                                      : Icons.lock_outline)
                                : (folder.id ==
                                          LocalItemRepository.inboxFolderId
                                      ? Icons.move_to_inbox_outlined
                                      : folder.id ==
                                            LocalItemRepository
                                                .smartTagsFolderId
                                      ? Icons.nfc
                                      : Icons.folder_outlined),
                            selectedIcon: folder.isLocked
                                ? (activeController.isFolderUnlocked(folder.id)
                                      ? Icons.lock_open
                                      : Icons.lock)
                                : (folder.id ==
                                          LocalItemRepository.inboxFolderId
                                      ? Icons.move_to_inbox
                                      : folder.id ==
                                            LocalItemRepository
                                                .smartTagsFolderId
                                      ? Icons.nfc
                                      : Icons.folder),
                            label: folder.name,
                            selected:
                                (inInbox || inTodo) &&
                                activeController.folderId == folder.id &&
                                activeController.topicId == null,
                            onTap: () => onSelectFolder(folder.id),
                            expanded: expandedFolderIds.contains(folder.id),
                            expandKey: Key('folder-expand-${folder.id}'),
                            onExpandTap: () => onToggleFolder(folder.id),
                            addKey: attachPrimaryKeys
                                ? Key('new-topic-${folder.id}')
                                : null,
                            onAddTap: () => onCreateTopicInFolder(folder),
                            addTooltip: 'New topic in ${folder.name}',
                            moreKey: attachPrimaryKeys
                                ? Key('folder-actions-${folder.id}')
                                : null,
                            onMoreTap: () => onCollectionActions(folder),
                            moreTooltip: 'Manage ${folder.name} folder',
                          ),
                          if (expandedFolderIds.contains(folder.id) &&
                              (!folder.isLocked ||
                                  activeController.isFolderUnlocked(folder.id)))
                            for (final topic
                                in activeController.topicsForFolder(folder.id))
                              Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: _SidebarNavRow(
                                  key: attachPrimaryKeys
                                      ? Key('topic-${topic.id}')
                                      : null,
                                  palette: palette,
                                  collapsed: false,
                                  icon: Icons.tag,
                                  selectedIcon: Icons.tag,
                                  label: topic.name,
                                  selected:
                                      (inInbox || inTodo) &&
                                      activeController.folderId == folder.id &&
                                      activeController.topicId == topic.id,
                                  onTap: () => onSelectTopicInFolder(
                                    folder.id,
                                    topic.id,
                                  ),
                                  onMoreTap: () => onCollectionActions(topic),
                                  moreTooltip: 'Manage ${topic.name} topic',
                                ),
                              ),
                        ],
                      if (foldersExpanded &&
                          activeController.supportsCollections &&
                          !activeController.folders.any(
                            (f) =>
                                f.id == LocalItemRepository.smartTagsFolderId,
                          ))
                        _SidebarNavRow(
                          key: attachPrimaryKeys
                              ? const Key('folder-smart-tags')
                              : null,
                          palette: palette,
                          collapsed: false,
                          icon: Icons.nfc,
                          selectedIcon: Icons.nfc,
                          label: 'Smart Tags',
                          selected:
                              (inInbox || inTodo) &&
                              activeController.folderId ==
                                  LocalItemRepository.smartTagsFolderId &&
                              activeController.topicId == null,
                          onTap: () => onSelectFolder(
                            LocalItemRepository.smartTagsFolderId,
                          ),
                        ),
                    ],
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1, color: palette.border),
                    ),
                    if (!collapsed)
                      _SidebarGroupHeader(
                        key: const Key('sidebar-spaces-header'),
                        title: 'SPACES',
                        expanded: spacesExpanded,
                        onToggle: onToggleSpaces,
                      )
                    else
                      IconButton(
                        key: const Key('sidebar-spaces-header'),
                        tooltip: spacesExpanded
                            ? 'Collapse Spaces'
                            : 'Expand Spaces',
                        onPressed: onToggleSpaces,
                        icon: Icon(
                          spacesExpanded
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                      ),
                    if (spacesExpanded) ...[
                      _SidebarNavRow(
                        key: attachPrimaryKeys
                            ? const Key('sidebar-section-todo')
                            : null,
                        palette: palette,
                        collapsed: collapsed,
                        icon: PactSection.todo.icon,
                        selectedIcon: PactSection.todo.selectedIcon,
                        label: PactSection.todo.label,
                        count:
                            (inTodo
                                    ? todoController.todoCount
                                    : inboxController.todoCount) >
                                0
                            ? '${inTodo ? todoController.todoCount : inboxController.todoCount}'
                            : null,
                        selected: selectedSection == PactSection.todo,
                        onTap: () => onSelectSection(PactSection.todo),
                      ),
                      _SidebarNavRow(
                        key: attachPrimaryKeys
                            ? const Key('sidebar-section-bin')
                            : null,
                        palette: palette,
                        collapsed: collapsed,
                        icon: PactSection.bin.icon,
                        selectedIcon: PactSection.bin.selectedIcon,
                        label: PactSection.bin.label,
                        selected: selectedSection == PactSection.bin,
                        onTap: () => onSelectSection(PactSection.bin),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: palette.border),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SidebarNavRow(
                      palette: palette,
                      collapsed: collapsed,
                      icon: PactSection.devices.icon,
                      selectedIcon: PactSection.devices.selectedIcon,
                      label: PactSection.devices.label,
                      selected: selectedSection == PactSection.devices,
                      showLiveDot: liveWebCount > 0,
                      count: liveWebCount > 0 ? '$liveWebCount' : null,
                      onTap: () => onSelectSection(PactSection.devices),
                    ),
                    const SizedBox(height: 2),
                    _SidebarNavRow(
                      palette: palette,
                      collapsed: collapsed,
                      icon: PactSection.settings.icon,
                      selectedIcon: PactSection.settings.selectedIcon,
                      label: PactSection.settings.label,
                      selected: selectedSection == PactSection.settings,
                      onTap: () => onSelectSection(PactSection.settings),
                    ),
                    const SizedBox(height: 2),
                    _SidebarNavRow(
                      key: const Key('sidebar-section-help'),
                      palette: palette,
                      collapsed: collapsed,
                      icon: PactSection.help.icon,
                      selectedIcon: PactSection.help.selectedIcon,
                      label: PactSection.help.label,
                      selected: selectedSection == PactSection.help,
                      onTap: () => onSelectSection(PactSection.help),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isRail) {
    if (isRail) {
      // The collapsed rail is too narrow for the name, so the mark is a
      // home button above the expand button.
      return SizedBox(
        height: 104,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              key: const Key('sidebar-brand-home'),
              tooltip: 'Go to the home screen',
              onPressed: onGoHome,
              icon: const _MonolithAccordMark(size: 24),
            ),
            IconButton(
              key: const Key('sidebar-collapse-btn'),
              tooltip: 'Expand sidebar',
              onPressed: onToggleCollapse,
              icon: const Icon(Icons.keyboard_double_arrow_right, size: 20),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 56,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: isRail ? 8 : 12),
        child: Row(
          mainAxisAlignment: isRail
              ? MainAxisAlignment.center
              : MainAxisAlignment.spaceBetween,
          children: [
            if (!isRail)
              Flexible(
                child: Tooltip(
                  message: 'Go to the home screen',
                  child: InkWell(
                    key: const Key('sidebar-brand-home'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: onGoHome,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      child: Semantics(
                        button: true,
                        label: 'PACT, go to the home screen',
                        excludeSemantics: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _MonolithAccordMark(size: 26),
                            const SizedBox(width: 10),
                            Text(
                              'PACT',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (isDrawer)
              IconButton(
                tooltip: 'Close menu',
                onPressed: onCloseDrawer,
                icon: const Icon(Icons.close),
              )
            else
              IconButton(
                key: const Key('sidebar-collapse-btn'),
                tooltip: collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                onPressed: onToggleCollapse,
                icon: Icon(
                  collapsed
                      ? Icons.keyboard_double_arrow_right
                      : Icons.keyboard_double_arrow_left,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposeArea(bool isRail, bool ready, bool attachPrimaryKeys) {
    final inTodo = selectedSection == PactSection.todo;
    final activeController = inTodo ? todoController : inboxController;
    final busy = activeController.pasting;
    final primaryKey = attachPrimaryKeys
        ? Key(inTodo ? 'new-todo' : 'new-note')
        : null;
    final primaryLabel = inTodo ? 'New To-Do' : 'New Note';
    if (isRail) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
        child: Column(
          children: [
            IconButton.filled(
              key: primaryKey,
              tooltip: primaryLabel,
              onPressed: ready ? onNewNote : null,
              style: IconButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
              ),
              icon: const Icon(Icons.add),
            ),
            const SizedBox(height: 6),
            IconButton.outlined(
              key: attachPrimaryKeys ? const Key('quick-paste') : null,
              tooltip: 'Paste clipboard',
              onPressed: ready && !busy ? onQuickPaste : null,
              icon: const Icon(Icons.content_paste, size: 18),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: primaryKey,
              onPressed: ready ? onNewNote : null,
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                primaryLabel,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            key: attachPrimaryKeys ? const Key('quick-paste') : null,
            onPressed: ready && !busy ? onQuickPaste : null,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            icon: const Icon(Icons.content_paste, size: 17),
            label: const Text('Paste'),
          ),
        ],
      ),
    );
  }
}

class _SidebarGroupHeader extends StatelessWidget {
  const _SidebarGroupHeader({
    super.key,
    required this.title,
    this.expanded,
    this.onToggle,
    this.trailingKey,
    this.trailingTooltip,
    this.onTrailingTap,
  });

  final String title;
  final bool? expanded;
  final VoidCallback? onToggle;
  final Key? trailingKey;
  final String? trailingTooltip;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final palette = PactThemePalette.resolve(Theme.of(context));
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 4, 4),
      child: Row(
        children: [
          if (onToggle == null)
            Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: palette.mutedText,
              ),
            )
          else
            Expanded(
              child: Semantics(
                button: true,
                expanded: expanded,
                label: '$title, ${expanded == true ? 'expanded' : 'collapsed'}',
                child: InkWell(
                  onTap: onToggle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      children: [
                        Icon(
                          expanded == true
                              ? Icons.expand_more
                              : Icons.chevron_right,
                          size: 18,
                          color: palette.mutedText,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            color: palette.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (onToggle == null) const Spacer(),
          if (onTrailingTap != null)
            IconButton(
              key: trailingKey,
              tooltip: trailingTooltip,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
              onPressed: onTrailingTap,
              icon: Icon(Icons.add, size: 17, color: palette.mutedText),
            ),
        ],
      ),
    );
  }
}

class _SidebarNavRow extends StatelessWidget {
  const _SidebarNavRow({
    super.key,
    required this.palette,
    required this.collapsed,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.showLiveDot = false,
    this.addKey,
    this.onAddTap,
    this.addTooltip,
    this.moreKey,
    this.onMoreTap,
    this.moreTooltip,
    this.expanded,
    this.expandKey,
    this.onExpandTap,
  });

  final PactThemePalette palette;
  final bool collapsed;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? count;
  final bool showLiveDot;
  final Key? addKey;
  final VoidCallback? onAddTap;
  final String? addTooltip;
  final Key? moreKey;
  final VoidCallback? onMoreTap;
  final String? moreTooltip;
  final bool? expanded;
  final Key? expandKey;
  final VoidCallback? onExpandTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? palette.accent : palette.mutedText;
    final content = Material(
      color: selected ? palette.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: palette.surfaceHover,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : 10,
            vertical: 9,
          ),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(selected ? selectedIcon : icon, size: 19, color: color),
                  if (showLiveDot)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.liveGreen,
                        ),
                      ),
                    ),
                ],
              ),
              if (!collapsed) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? palette.accent
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    count!,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: color,
                    ),
                  ),
                ],
                if (onExpandTap != null)
                  IconButton(
                    key: expandKey,
                    tooltip: expanded == true
                        ? 'Hide topics in $label'
                        : 'Show topics in $label',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onExpandTap,
                    icon: Icon(
                      expanded == true
                          ? Icons.expand_less
                          : Icons.chevron_right,
                      size: 18,
                      color: palette.mutedText,
                    ),
                  ),
                if (onAddTap != null) ...[
                  const SizedBox(width: 2),
                  IconButton(
                    key: addKey,
                    tooltip: addTooltip,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onAddTap,
                    icon: Icon(Icons.add, size: 16, color: palette.mutedText),
                  ),
                ],
                if (onMoreTap != null) ...[
                  const SizedBox(width: 2),
                  IconButton(
                    key: moreKey,
                    tooltip: moreTooltip,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: onMoreTap,
                    icon: Icon(
                      Icons.more_horiz,
                      size: 16,
                      color: palette.mutedText,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );

    if (collapsed) {
      return Tooltip(message: label, child: content);
    }
    return content;
  }
}

class _SlimTopBar extends StatelessWidget {
  const _SlimTopBar({
    required this.palette,
    required this.theme,
    required this.wide,
    required this.selectedSection,
    required this.inboxController,
    required this.todoController,
    required this.searchController,
    required this.liveWebCount,
    required this.onOpenDrawer,
    required this.onOpenDevices,
    required this.onOpenHelp,
    required this.onSearchChanged,
  });

  final PactThemePalette palette;
  final ThemeData theme;
  final bool wide;
  final PactSection selectedSection;
  final InboxWorkspaceController inboxController;
  final InboxWorkspaceController todoController;
  final TextEditingController searchController;
  final int liveWebCount;
  final VoidCallback onOpenDrawer;
  final VoidCallback onOpenDevices;
  final VoidCallback onOpenHelp;
  final ValueChanged<String> onSearchChanged;

  @override
  Widget build(BuildContext context) {
    final inInbox = selectedSection == PactSection.inbox;
    final inTodo = selectedSection == PactSection.todo;
    final activeController = inTodo ? todoController : inboxController;
    final showNotesTools =
        (inInbox && inboxController.view != InboxFilterView.peer) || inTodo;
    final title = (inInbox || inTodo)
        ? activeController.scopeTitle
        : selectedSection.label;

    return Container(
      height: 56,
      padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 8),
      decoration: BoxDecoration(
        color: palette.bg,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth;
          final liveChipReserve = liveWebCount > 0 ? 150.0 : 0.0;
          final compactTools = (room - liveChipReserve) < 640;
          final searchWidth =
              (room - (compactTools ? 270 : 390) - liveChipReserve).clamp(
                100.0,
                240.0,
              );

          return Row(
            children: [
              if (!wide) ...[
                IconButton(
                  key: const Key('mobile-drawer-btn'),
                  tooltip: 'Open sidebar',
                  onPressed: onOpenDrawer,
                  icon: const Icon(Icons.menu),
                ),
                const SizedBox(width: 2),
              ],
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (showNotesTools) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${activeController.visibleCount}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (liveWebCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    key: const Key('shell-web-live-chip'),
                    avatar: Icon(
                      Icons.public,
                      size: 16,
                      color: palette.liveGreen,
                    ),
                    label: Text(
                      wide && !compactTools
                          ? 'Browser · $liveWebCount live'
                          : '$liveWebCount',
                    ),
                    tooltip: 'Active PACT Web session — tap to manage',
                    onPressed: onOpenDevices,
                  ),
                ),
              if (selectedSection != PactSection.help)
                IconButton(
                  key: const Key('section-help-button'),
                  tooltip: 'Help with ${selectedSection.label}',
                  onPressed: onOpenHelp,
                  icon: const Icon(Icons.help_outline, size: 20),
                ),
              if (showNotesTools && wide) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: searchWidth,
                  height: 36,
                  child: _TopSearchField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                  ),
                ),
                const SizedBox(width: 6),
                if (compactTools)
                  IconButton(
                    key: const Key('open-files'),
                    tooltip: 'Open file',
                    onPressed: activeController.ready
                        ? () => activeController.onOpenFiles?.call()
                        : null,
                    icon: const Icon(Icons.file_open_outlined, size: 20),
                  )
                else
                  OutlinedButton.icon(
                    key: const Key('open-files'),
                    onPressed: activeController.ready
                        ? () => activeController.onOpenFiles?.call()
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.file_open_outlined, size: 17),
                    label: const Text('Open file'),
                  ),
                IconButton(
                  tooltip: activeController.grid ? 'Show list' : 'Show grid',
                  onPressed: activeController.toggleGrid,
                  icon: Icon(
                    activeController.grid
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_outlined,
                    size: 20,
                  ),
                ),
              ] else if (showNotesTools && !wide) ...[
                IconButton(
                  key: const Key('quick-paste'),
                  tooltip: 'Paste clipboard',
                  onPressed: activeController.ready && !activeController.pasting
                      ? () => activeController.onQuickPaste?.call()
                      : null,
                  icon: const Icon(Icons.content_paste, size: 20),
                ),
                IconButton(
                  key: const Key('open-files'),
                  tooltip: 'Open file',
                  onPressed: activeController.ready
                      ? () => activeController.onOpenFiles?.call()
                      : null,
                  icon: const Icon(Icons.file_open_outlined, size: 20),
                ),
                IconButton(
                  tooltip: activeController.grid ? 'Show list' : 'Show grid',
                  onPressed: activeController.toggleGrid,
                  icon: Icon(
                    activeController.grid
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_outlined,
                    size: 20,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _TopSearchField extends StatelessWidget {
  const _TopSearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('inbox-search'),
      controller: controller,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 13.5),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        prefixIcon: const Icon(Icons.search, size: 18),
        hintText: 'Search notes…',
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
    );
  }
}

class _MonolithAccordMark extends StatelessWidget {
  const _MonolithAccordMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: const Color(0xFF06090D),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.45),
        ),
      ),
      child: CustomPaint(painter: _MonolithAccordPainter()),
    );
  }
}

class _MonolithAccordPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pillar1 = Paint()..color = const Color(0xFF0284C7);
    final pillar2 = Paint()..color = const Color(0xFFD97706);
    final pillar3 = Paint()..color = const Color(0xFF059669);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = size.height * 0.08
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final barW = w * 0.2;
    final radius = Radius.circular(barW / 2);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.1, h * 0.32, barW, h * 0.58),
        radius,
      ),
      pillar1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.4, h * 0.1, barW, h * 0.8),
        radius,
      ),
      pillar2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.7, h * 0.22, barW, h * 0.68),
        radius,
      ),
      pillar3,
    );
    canvas.drawLine(
      Offset(w * 0.04, h * 0.56),
      Offset(w * 0.96, h * 0.56),
      line,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
