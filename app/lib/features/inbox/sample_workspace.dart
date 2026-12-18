import '../../data/local_item_repository.dart';

/// Adds only disposable, clearly labelled examples. Repeating the action
/// never creates another copy of an unchanged sample note.
class SampleWorkspace {
  static const welcome =
      'PACT SAMPLE · Welcome! Write a note, pin it, or organize it into a folder.';
  static const checklist =
      'PACT SAMPLE · Grocery list (fake data):\n- Espresso beans\n- Sourdough loaf\n- Green tea';
  static const browser =
      'PACT SAMPLE · Browser view: open pact-web-preview.suvra-stg.workers.dev, scan its QR with your phone, compare the code, and approve only the notes you choose.';

  static Future<int> load(ItemStore store) async {
    if (store is! LocalItemRepository) {
      final existing = {for (final item in await store.listItems()) item.body};
      var created = 0;
      for (final body in [welcome, checklist, browser]) {
        if (existing.add(body)) {
          await store.createText(body);
          created++;
        }
      }
      return created;
    }

    final existing = {
      for (final item in await store.listAllCollectionItems()) item.body,
    };
    if ([welcome, checklist, browser].every(existing.contains)) return 0;
    final folders = await store.listCollections('folder');
    final topics = await store.listCollections('topic');
    final demoFolder =
        folders
            .where((f) => f.name.toLowerCase() == 'pact samples')
            .firstOrNull ??
        await store.createCollection('folder', 'PACT Samples');
    final guideTopic =
        topics.where((t) => t.name.toLowerCase() == 'sample').firstOrNull ??
        await store.createCollection('topic', 'Sample');

    var created = 0;
    for (final body in [welcome, checklist, browser]) {
      if (!existing.add(body)) continue;
      if (body == welcome) {
        await store.createTextInFolder(
          body,
          LocalItemRepository.inboxFolderId,
          topicIds: [guideTopic.id],
        );
      } else {
        await store.createTextInFolder(body, demoFolder.id);
      }
      created++;
    }
    return created;
  }
}
