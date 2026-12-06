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
  }) async =>
      (folderId == null || folderId == note.folderId) &&
          (topicId == null || note.topicIds.contains(topicId))
      ? [note]
      : [];

  @override
  Future<List<PactCollection>> listCollections(String kind) async =>
      kind == 'folder' ? List.of(folders) : List.of(topics);

  @override
  Future<List<LocalPhoto>> listPhotos({
    String query = '',
    String? folderId,
    String? topicId,
    bool inBin = false,
  }) async => const [];

  @override
  Future<PactCollection> createCollection(String kind, String name) async {
    final collection = PactCollection(
      id: 'fake-${folders.length}',
      name: name,
      kind: kind,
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
}
