import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/folder_lock_service.dart';
import 'package:pact/features/settings/settings_panel.dart';
import 'package:pact/features/shell/pact_shell.dart';
import 'package:pact/settings/appearance_settings.dart';
import 'package:pact/sync/web_relay_client.dart';
import 'package:pact/sync/web_relay_scope_loader.dart';

class _AppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async => value = settings;
}

class _FakeLockService implements FolderLockService {
  _FakeLockService({this.supports = true});

  bool supports;
  bool authSucceeds = true;
  final List<bool> secureHistory = [];
  int authCalls = 0;

  @override
  Future<bool> get supportsDeviceAuth async => supports;

  @override
  Future<bool> authenticateWithDevice(String reason) async {
    authCalls++;
    return authSucceeds;
  }

  @override
  Future<void> setSecureScreen(bool enabled) async {
    secureHistory.add(enabled);
  }
}

class _HierarchyFakeRepository implements LocalItemRepository {
  final List<PactCollection> folders = [
    const PactCollection(
      id: LocalItemRepository.inboxFolderId,
      name: 'Inbox',
      kind: 'folder',
    ),
    const PactCollection(id: 'work', name: 'Work', kind: 'folder'),
    const PactCollection(
      id: 'secret',
      name: 'Secret',
      kind: 'folder',
      isLocked: true,
    ),
  ];

  final List<PactCollection> topics = [
    const PactCollection(
      id: 'inbox-general',
      name: 'General',
      kind: 'topic',
      parentFolderId: LocalItemRepository.inboxFolderId,
    ),
    const PactCollection(
      id: 'work-sprint',
      name: 'Sprint',
      kind: 'topic',
      parentFolderId: 'work',
    ),
    const PactCollection(
      id: 'secret-keys',
      name: 'RecoveryKeys',
      kind: 'topic',
      parentFolderId: 'secret',
    ),
  ];

  final Map<String, String?> _passHashes = {};

  final List<LocalItem> notes = [
    LocalItem(
      id: 'n-inbox',
      body: 'Default inbox note',
      createdAt: DateTime.utc(2026, 1, 1),
      isPinned: false,
      folderId: LocalItemRepository.inboxFolderId,
      topicIds: const ['inbox-general'],
    ),
    LocalItem(
      id: 'n-work',
      body: 'Sprint kickoff checklist',
      createdAt: DateTime.utc(2026, 1, 2),
      isPinned: false,
      folderId: 'work',
      topicIds: const ['work-sprint'],
    ),
    LocalItem(
      id: 'n-secret',
      body: 'Confidential personal emergency code',
      createdAt: DateTime.utc(2026, 1, 3),
      isPinned: false,
      folderId: 'secret',
      topicIds: const ['secret-keys'],
    ),
  ];

  bool _isLockedFolder(String folderId) =>
      folders.any((f) => f.id == folderId && f.isLocked);

  @override
  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async {
    if (kind == 'folder') return List.of(folders);
    return topics
        .where(
          (t) =>
              parentFolderId == null ||
              (t.parentFolderId ?? LocalItemRepository.inboxFolderId) ==
                  parentFolderId,
        )
        .toList(growable: false);
  }

  @override
  Future<List<LocalItem>> listCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    bool allowLocked = false,
  }) async {
    final trimmed = query.trim().toLowerCase();
    return notes
        .where((item) {
          if (!allowLocked && _isLockedFolder(item.folderId)) return false;
          if (folderId != null && item.folderId != folderId) return false;
          if (topicId != null && !item.topicIds.contains(topicId)) return false;
          if (trimmed.isNotEmpty &&
              !item.body.toLowerCase().contains(trimmed)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  @override
  Future<List<LocalItem>> listAllCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    bool allowLocked = false,
  }) => listCollectionItems(
    query: query,
    folderId: folderId,
    topicId: topicId,
    allowLocked: allowLocked,
  );

  @override
  Future<LocalItem?> activeTextNote(
    String id, {
    bool includeLocked = true,
  }) async {
    for (final note in notes) {
      if (note.id == id) {
        if (!includeLocked && _isLockedFolder(note.folderId)) return null;
        return note;
      }
    }
    return null;
  }

  @override
  Future<List<LocalPhoto>> listPhotos({
    String query = '',
    String? folderId,
    String? topicId,
    String? noteId,
    bool inBin = false,
    bool allowLocked = false,
  }) async => const [];

  @override
  Future<PactCollection> createCollection(
    String kind,
    String name, {
    String? parentFolderId,
    bool isLocked = false,
    String? passcodeHash,
  }) async {
    final trimmed = name.trim();
    final created = PactCollection(
      id: '$kind-${folders.length + topics.length + 1}',
      name: trimmed,
      kind: kind,
      parentFolderId: kind == 'topic'
          ? (parentFolderId ?? LocalItemRepository.inboxFolderId)
          : null,
      isLocked: kind == 'folder' && isLocked,
      hasPasscode: kind == 'folder' && isLocked && passcodeHash != null,
    );
    if (kind == 'folder') {
      folders.add(created);
      if (isLocked && passcodeHash != null) {
        _passHashes[created.id] = passcodeHash;
      }
    } else {
      topics.add(created);
    }
    return created;
  }

  @override
  Future<void> setFolderLocked(
    String folderId, {
    required bool locked,
    String? passcodeHash,
  }) async {
    final idx = folders.indexWhere((f) => f.id == folderId);
    if (idx < 0) return;
    final old = folders[idx];
    folders[idx] = PactCollection(
      id: old.id,
      name: old.name,
      kind: old.kind,
      isLocked: locked,
      hasPasscode: locked && passcodeHash != null,
    );
    _passHashes[folderId] = locked ? passcodeHash : null;
  }

  @override
  Future<bool> checkFolderPasscode(String folderId, String passcode) =>
      verifyFolderPasscode(passcode, _passHashes[folderId]);

  @override
  Future<PeerNoteSnapshot?> latestTrustedPeerSnapshot() async => null;

  @override
  Future<PactCollection> ensureSmartTagsFolder() async {
    for (final folder in folders) {
      if (folder.id == LocalItemRepository.smartTagsFolderId) return folder;
    }
    const created = PactCollection(
      id: LocalItemRepository.smartTagsFolderId,
      name: 'Smart Tags',
      kind: 'folder',
    );
    folders.add(created);
    return created;
  }

  @override
  Future<List<LocalPhoto>> photosForNote(
    String noteId, {
    bool allowLocked = false,
  }) async => const [];

  @override
  Future<Map<String, List<LocalPhoto>>> photosForNotes(
    List<String> noteIds, {
    bool allowLocked = false,
  }) async => const {};

  @override
  Future<void> attachPhotoToNote(String photoId, String noteId) async {}

  @override
  Future<void> detachPhotoFromNote(String photoId) async {}

  @override
  Future<void> setPeerClipboardAllowed(
    String peerId, {
    required bool allowed,
  }) async {}

  @override
  Future<bool> isPeerClipboardAllowed(String peerId) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'hashFolderPasscode & verifyFolderPasscode verify PBKDF2 digests',
    () async {
      final hash = await hashFolderPasscode('pact-secret-123');
      expect(hash.startsWith('v1:'), isTrue);
      expect(await verifyFolderPasscode('pact-secret-123', hash), isTrue);
      expect(await verifyFolderPasscode('wrong-pass', hash), isFalse);
      expect(await verifyFolderPasscode('pact-secret-123', null), isFalse);
      expect(
        await verifyFolderPasscode('pact-secret-123', 'malformed'),
        isFalse,
      );
    },
  );

  test('WebRelayScopeLoader excludes locked folders and child notes', () async {
    final repo = _HierarchyFakeRepository();

    final singleLocked = await loadScopedWebNotes(
      repo,
      const WebSyncScope(
        kind: WebSyncScopeKind.singleNote,
        targetId: 'n-secret',
        label: 'Secret note',
      ),
    );
    expect(singleLocked, isEmpty);

    await expectLater(
      loadScopedWebNotes(
        repo,
        const WebSyncScope(
          kind: WebSyncScopeKind.folder,
          targetId: 'secret',
          label: 'Secret',
        ),
      ),
      throwsStateError,
    );

    await expectLater(
      loadScopedWebNotes(
        repo,
        const WebSyncScope(
          kind: WebSyncScopeKind.topic,
          targetId: 'secret-keys',
          label: 'RecoveryKeys',
        ),
      ),
      throwsStateError,
    );

    final workNotes = await loadScopedWebNotes(
      repo,
      const WebSyncScope(
        kind: WebSyncScopeKind.folder,
        targetId: 'work',
        label: 'Work',
      ),
    );
    expect(workNotes.map((n) => n.id), ['n-work']);
  });

  testWidgets(
    'Hierarchical folder->topic sidebar, private folder lock/auto-lock, web URL, no Vault, and step-by-step Back work cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? copiedClipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedClipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final repo = _HierarchyFakeRepository();
      final lockService = _FakeLockService();
      final appearance = AppearanceController(_AppearanceStore());
      await appearance.load();
      addTearDown(appearance.dispose);

      final theme = ThemeData(
        brightness: Brightness.dark,
        extensions: [PactThemePalette.of(PactTheme.dark, Brightness.dark)],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (navContext) => Scaffold(
              body: Center(
                child: FilledButton(
                  key: const Key('open-shell'),
                  onPressed: () => Navigator.of(navContext).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PactShell(
                        openRepository: () async => repo,
                        appearance: appearance,
                        folderLock: lockService,
                      ),
                    ),
                  ),
                  child: const Text('Launch Shell'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-shell')));
      await tester.pumpAndSettle();

      // 1. No Private Vault in sidebar; default Inbox + Work + Secret folders exist.
      expect(find.text('Private Vault'), findsNothing);
      expect(find.byKey(const Key('folder-inbox')), findsNothing);
      await tester.tap(find.byKey(const Key('sidebar-folders-header')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('folder-inbox')), findsOneWidget);
      expect(find.byKey(const Key('folder-work')), findsOneWidget);
      expect(find.byKey(const Key('folder-secret')), findsOneWidget);

      // 2. Topics start closed, then unlocked folders can reveal them.
      expect(find.byKey(const Key('topic-inbox-general')), findsNothing);
      await tester.tap(find.byKey(const Key('folder-expand-inbox')));
      await tester.tap(find.byKey(const Key('folder-expand-work')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('topic-inbox-general')), findsOneWidget);
      expect(find.byKey(const Key('topic-work-sprint')), findsOneWidget);
      expect(find.byKey(const Key('topic-secret-keys')), findsNothing);
      expect(find.text('Default inbox note'), findsOneWidget);
      expect(find.text('Sprint kickoff checklist'), findsOneWidget);
      expect(find.text('Confidential personal emergency code'), findsNothing);

      // 3. Selecting locked folder opens private gate; unlocking reveals notes & child topics.
      await tester.scrollUntilVisible(
        find.byKey(const Key('folder-secret')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('folder-secret')),
          matching: find.text('Secret'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('locked-folder-gate')), findsOneWidget);
      expect(find.text('Confidential personal emergency code'), findsNothing);

      await tester.tap(find.byKey(const Key('unlock-folder-btn')));
      await tester.pumpAndSettle();
      expect(lockService.authCalls, 1);
      expect(lockService.secureHistory.last, isTrue);
      expect(find.byKey(const Key('unlocked-private-banner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('folder-expand-secret')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('topic-secret-keys')), findsOneWidget);
      expect(find.text('Confidential personal emergency code'), findsOneWidget);

      // 4. Navigating away to Settings auto-locks private folders, and Privacy section is gone.
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(lockService.secureHistory.last, isFalse);
      expect(find.text('PRIVACY & DEVICES'), findsNothing);
      // Settings is longer than the test screen; scroll to the section.
      await tester.scrollUntilVisible(
        find.text('DEVICES & RECOVERY'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPanel),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('DEVICES & RECOVERY'), findsOneWidget);

      // 5. Devices section exposes PACT Web URL box & Copy button at top.
      await tester.tap(find.text('Devices & Web Sync').last);
      await tester.pumpAndSettle();
      final urlBox = find.byKey(const Key('pact-web-url-box'));
      await tester.ensureVisible(urlBox);
      await tester.pumpAndSettle();
      expect(urlBox, findsOneWidget);
      expect(find.text(WebRelayClient.defaultOrigin), findsOneWidget);
      final copyUrlBtn = find.byKey(const Key('pact-web-copy-url'));
      await tester.tap(copyUrlBtn);
      await tester.pumpAndSettle();
      expect(copiedClipboard, WebRelayClient.defaultOrigin);

      // 6. Step back via system Back button: Devices -> Settings -> Secret (re-locked!) -> All notes.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPanel), findsOneWidget);
      expect(find.byType(PactShell), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Secret folder is re-locked when returning from Settings!
      expect(find.byKey(const Key('locked-folder-gate')), findsOneWidget);
      expect(find.text('Confidential personal emergency code'), findsNothing);
      expect(find.byType(PactShell), findsOneWidget);

      // Select Work -> Sprint, enter search, press Back step-by-step:
      // Clear search -> Work folder -> All notes -> exit PactShell.
      await tester.tap(find.byKey(const Key('topic-work-sprint')));
      await tester.pumpAndSettle();
      expect(find.text('Work › Sprint'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Sprint');
      await tester.pumpAndSettle();

      // Back #1 clears search without leaving Sprint.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Work › Sprint'), findsOneWidget);
      expect(find.byType(PactShell), findsOneWidget);

      // Back #2 steps back to Secret folder (re-locked), Back #3 returns to All notes.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PactShell), findsOneWidget);
      expect(find.byKey(const Key('locked-folder-gate')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PactShell), findsOneWidget);
      expect(find.text('Default inbox note'), findsOneWidget);

      // One final Back at All notes root now exits PactShell back to Launcher!
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PactShell), findsNothing);
      expect(find.byKey(const Key('open-shell')), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop passcode lock unlocks folder cleanly and phone drawer closes on Back first',
    (tester) async {
      tester.view.physicalSize = const Size(400, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _HierarchyFakeRepository();
      final hash = await hashFolderPasscode('alpha99');
      await repo.setFolderLocked('work', locked: true, passcodeHash: hash);
      final lockService = _FakeLockService(supports: false);
      final appearance = AppearanceController(_AppearanceStore());
      await appearance.load();
      addTearDown(appearance.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            extensions: [PactThemePalette.of(PactTheme.dark, Brightness.dark)],
          ),
          home: PactShell(
            openRepository: () async => repo,
            appearance: appearance,
            folderLock: lockService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open drawer, tap locked Work folder.
      await tester.tap(find.byKey(const Key('mobile-drawer-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);

      // Pressing Back while drawer is open closes the drawer ONLY.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(PactShell), findsOneWidget);

      // Re-open drawer, tap locked Work folder, enter passcode to unlock.
      await tester.tap(find.byKey(const Key('mobile-drawer-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sidebar-folders-header')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('locked-folder-gate')), findsOneWidget);

      await tester.tap(find.byKey(const Key('unlock-folder-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('folder-passcode-field')),
        'alpha99',
      );
      await tester.tap(find.byKey(const Key('folder-passcode-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Sprint kickoff checklist'), findsOneWidget);
      expect(find.byKey(const Key('unlocked-private-banner')), findsOneWidget);

      // App pause lifecycle re-locks unlocked folder automatically before resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('locked-folder-gate')), findsOneWidget);
      expect(find.text('Sprint kickoff checklist'), findsNothing);
    },
  );
}
