import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/inbox_panel.dart';
import 'package:pact/settings/appearance_settings.dart';

class _AppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();
  @override
  Future<AppearanceSettings> load() async => value;
  @override
  Future<void> save(AppearanceSettings settings) async => value = settings;
}

// Keep widget gestures on deterministic in-memory data. The SQLite migration,
// journal and persistence paths are exercised separately in collections_test.
class _CollectionStore implements LocalItemRepository {
  _CollectionStore(this.note);

  LocalItem note;
  final List<PactCollection> folders = [
    const PactCollection(
      id: LocalItemRepository.inboxFolderId,
      name: 'Inbox',
      kind: 'folder',
    ),
  ];
  final List<PactCollection> topics = [];

  @override
  Future<List<LocalItem>> listCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    bool allowLocked = false,
  }) async =>
      (folderId == null || folderId == note.folderId) &&
          (topicId == null || note.topicIds.contains(topicId))
      ? [note]
      : [];

  @override
  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async => kind == 'folder'
      ? List.of(folders)
      : topics
            .where(
              (topic) =>
                  parentFolderId == null ||
                  topic.parentFolderId == parentFolderId,
            )
            .toList(growable: false);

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
    final collection = PactCollection(
      id: 'fake-${kind == 'folder' ? folders.length : topics.length}',
      name: name,
      kind: kind,
      parentFolderId: kind == 'topic'
          ? (parentFolderId ?? LocalItemRepository.inboxFolderId)
          : null,
      isLocked: kind == 'folder' && isLocked,
      hasPasscode: kind == 'folder' && isLocked && passcodeHash != null,
    );
    (kind == 'folder' ? folders : topics).add(collection);
    return collection;
  }

  @override
  Future<List<String>> topicIdsForItem(String itemId) async => note.topicIds;

  @override
  Future<void> organizeItem(
    String itemId, {
    String? folderId,
    List<String>? topicIds,
  }) async {
    note = LocalItem(
      id: note.id,
      body: note.body,
      createdAt: note.createdAt,
      isPinned: note.isPinned,
      folderId: folderId ?? note.folderId,
      topicIds: topicIds ?? note.topicIds,
    );
  }

  @override
  Future<PeerNoteSnapshot?> latestTrustedPeerSnapshot() async => null;

  @override
  Future<PactCollection> ensureSmartTagsFolder() async => const PactCollection(
    id: LocalItemRepository.smartTagsFolderId,
    name: 'Smart Tags',
    kind: 'folder',
  );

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

class _PhotoStore extends _CollectionStore {
  _PhotoStore(super.note, this.photo);

  final LocalPhoto photo;
  bool deleted = false;
  bool failDelete = false;

  @override
  Future<List<LocalPhoto>> listPhotos({
    String query = '',
    String? folderId,
    String? topicId,
    String? noteId,
    bool inBin = false,
    bool allowLocked = false,
  }) async => deleted || inBin ? const [] : [photo];

  @override
  Future<void> movePhotoToBin(String id) async {
    if (failDelete) throw StateError('Storage unavailable');
    deleted = true;
  }
}

void main() {
  testWidgets('notes can be organized through the folder and topic UI', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 950);
    tester.view.devicePixelRatio = 1;
    final note = LocalItem(
      id: 'fake-note',
      body: 'Fake collection note',
      createdAt: DateTime.utc(2026),
      isPinned: false,
    );
    final repository = _CollectionStore(note);
    final appearance = AppearanceController(_AppearanceStore());
    await appearance.load();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InboxPanel(
              openRepository: () async => repository,
              appearance: appearance,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-folder')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Work');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      expect(find.text('Work'), findsWidgets);
      // The new folder is empty until the note is explicitly moved.
      expect(find.text('Fake collection note'), findsNothing);
      await tester.tap(find.byKey(const Key('all-folders')));
      await tester.pumpAndSettle();
      final card = find.byKey(Key('note-${note.id}'));
      await tester.ensureVisible(card);
      await tester.longPress(card);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folder & topics'));
      await tester.pumpAndSettle();
      final folder = (await repository.listCollections('folder'))
          .firstWhere((entry) => entry.name == 'Work');
      await tester.tap(find.byKey(Key('organizer-folder-${folder.id}')));
      await tester.tap(find.byKey(const Key('organizer-save')));
      await tester.pumpAndSettle();
      expect(repository.note.folderId, folder.id);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });

  testWidgets('photo deletion needs confirmation and reports storage failure', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 950);
    tester.view.devicePixelRatio = 1;
    final repository = _PhotoStore(
      LocalItem(
        id: 'fake-note',
        body: 'Fake note',
        createdAt: DateTime.utc(2026),
        isPinned: false,
      ),
      LocalPhoto(
        id: 'fake-photo',
        name: 'fake-photo.png',
        mimeType: 'image/png',
        byteLength: 1,
        sha256Hex: 'fake',
        createdAt: DateTime.utc(2026),
        folderId: LocalItemRepository.inboxFolderId,
        topicIds: const [],
        filePath: 'missing-fake-photo.png',
      ),
    );
    final appearance = AppearanceController(_AppearanceStore());
    await appearance.load();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InboxPanel(
              openRepository: () async => repository,
              appearance: appearance,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final options = find.byTooltip('Photo options');
      await tester.ensureVisible(options);
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin').last);
      await tester.pumpAndSettle();
      expect(find.text('Move photo to Recycle Bin?'), findsOneWidget);
      expect(repository.deleted, isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.deleted, isFalse);

      repository.failDelete = true;
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin').last);
      await tester.pumpAndSettle();
      expect(repository.deleted, isFalse);
      expect(
        find.text('Could not move this photo to Bin. Try again.'),
        findsOneWidget,
      );

      repository.failDelete = false;
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin').last);
      await tester.pumpAndSettle();
      expect(repository.deleted, isTrue);
      expect(find.text('fake-photo.png'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });
}
