import '../data/local_item_repository.dart';
import 'web_relay_client.dart';

Future<List<WebSyncedNotePayload>> loadScopedWebNotes(
  LocalItemRepository repo,
  WebSyncScope scope,
) async {
  final folders = await repo.listCollections('folder');
  final topics = await repo.listCollections('topic');
  final lockedFolderIds = {
    for (final f in folders)
      if (f.isLocked) f.id,
  };
  final folderMap = {for (final f in folders) f.id: f.name};
  final topicMap = {for (final t in topics) t.id: t.name};

  if (scope.kind == WebSyncScopeKind.folder &&
      scope.targetId != null &&
      lockedFolderIds.contains(scope.targetId)) {
    throw StateError('Locked private folders cannot be shared in a browser.');
  }
  if (scope.kind == WebSyncScopeKind.topic && scope.targetId != null) {
    final topic = topics.where((t) => t.id == scope.targetId).firstOrNull;
    if (topic != null &&
        lockedFolderIds.contains(
          topic.parentFolderId ?? LocalItemRepository.inboxFolderId,
        )) {
      throw StateError(
        'Topics inside a locked private folder cannot be shared in a browser.',
      );
    }
  }

  if (scope.kind == WebSyncScopeKind.clipboardOnly) {
    return const [];
  }

  final items = switch (scope.kind) {
    WebSyncScopeKind.allNotes => await repo.listAllCollectionItems(),
    WebSyncScopeKind.folder => await repo.listAllCollectionItems(
      folderId: scope.targetId,
    ),
    WebSyncScopeKind.topic => await repo.listAllCollectionItems(
      topicId: scope.targetId,
    ),
    WebSyncScopeKind.singleNote => [
      if (scope.targetId != null)
        ?(await repo.activeTextNote(scope.targetId!, includeLocked: false)),
    ],
    WebSyncScopeKind.clipboardOnly => const [],
  };
  final visibleItems = items
      .where((item) => !lockedFolderIds.contains(item.folderId))
      .toList(growable: false);
  final photosByNote = await repo.photosForNotes([
    for (final item in visibleItems) item.id,
  ]);

  return visibleItems
      .map(
        (item) => WebSyncedNotePayload(
          id: item.id,
          body: item.body,
          isPinned: item.isPinned,
          folderName: folderMap[item.folderId] ?? 'Inbox',
          topicNames: [for (final id in item.topicIds) ?topicMap[id]],
          hasPhoto: (photosByNote[item.id] ?? const []).isNotEmpty,
          updatedAtMs: item.createdAt.millisecondsSinceEpoch,
        ),
      )
      .toList(growable: false);
}
