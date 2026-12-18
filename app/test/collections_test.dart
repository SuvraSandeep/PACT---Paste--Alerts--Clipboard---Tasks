import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/data/notes_backup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('v10 notes migrate into Inbox without changing identity', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-collections-upgrade-',
    );
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      final before = await LocalItemRepository.openAt(path);
      final note = await before.createText('Fake migration note');
      await before.close();
      sqfliteFfiInit();
      final legacy = await databaseFactoryFfi.openDatabase(path);
      await legacy.execute('DROP INDEX items_active_folder');
      await legacy.execute('DROP INDEX item_topics_topic');
      await legacy.execute('DROP TABLE item_topics');
      await legacy.execute('DROP INDEX collections_active_name');
      await legacy.execute('DROP TABLE collections');
      await legacy.execute('ALTER TABLE items DROP COLUMN folder_id');
      await legacy.execute('PRAGMA user_version = 10');
      await legacy.close();
      final after = await LocalItemRepository.openAt(path);
      expect((await after.listItems()).single.id, note.id);
      expect(
        (await after.listItems()).single.folderId,
        LocalItemRepository.inboxFolderId,
      );
      expect((await after.listCollections('folder')).single.name, 'Inbox');
      await after.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('folders and topics organize notes and survive restart', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-collections-',
    );
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      var repository = await LocalItemRepository.openAt(path);
      final work = await repository.createCollection('folder', 'Work');
      final idea = await repository.createCollection('topic', 'Ideas');
      await expectLater(
        repository.createCollection('folder', ' work '),
        throwsArgumentError,
      );
      final note = await repository.createTextInFolder('Fake plan', work.id);
      await repository.organizeItem(
        note.id,
        folderId: work.id,
        topicIds: [idea.id],
      );
      expect(
        (await repository.listCollectionItems(folderId: work.id)).single.id,
        note.id,
      );
      expect(
        (await repository.listCollectionItems(topicId: idea.id)).single.id,
        note.id,
      );
      await repository.close();
      repository = await LocalItemRepository.openAt(path);
      expect((await repository.listItems()).single.folderId, work.id);
      expect((await repository.listItems()).single.topicIds, [idea.id]);
      await repository.deleteCollection(work.id);
      expect(
        (await repository.listItems()).single.folderId,
        LocalItemRepository.inboxFolderId,
      );
      await repository.deleteCollection(idea.id);
      expect((await repository.listItems()).single.topicIds, isEmpty);
      expect((await repository.listItems()).single.body, 'Fake plan');
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'collection journal replays to an owned peer and verifies scope',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-collection-sync-',
      );
      try {
        final sender = await LocalItemRepository.openAt(
          '${directory.path}/a.sqlite',
        );
        final receiver = await LocalItemRepository.openAt(
          '${directory.path}/b.sqlite',
        );
        final work = await sender.createCollection('folder', 'Work');
        final idea = await sender.createCollection('topic', 'Idea');
        final note = await sender.createTextInFolder(
          'Fake shared note',
          work.id,
        );
        await sender.setItemTopics(note.id, [idea.id]);
        final changes = await sender.localChangesAfter(0);
        final actor = changes.first.actorId;
        await receiver.trustOwnDevice('sender', actorId: actor);
        expect(
          await receiver.applyAuthenticatedChanges(actor, changes),
          changes.last.sequence,
        );
        expect(
          (await receiver.listCollectionItems(folderId: work.id)).single.id,
          note.id,
        );
        expect(
          (await receiver.listCollectionItems(topicId: idea.id)).single.id,
          note.id,
        );
        expect(
          (await receiver.textInventory()).digest,
          (await sender.textInventory()).digest,
        );
        await sender.close();
        await receiver.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('encrypted backup keeps folder and topic assignments', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-collection-backup-',
    );
    try {
      final source = await LocalItemRepository.openAt(
        '${directory.path}/a.sqlite',
      );
      final target = await LocalItemRepository.openAt(
        '${directory.path}/b.sqlite',
      );
      final work = await source.createCollection('folder', 'Work');
      final topic = await source.createCollection('topic', 'Idea');
      final note = await source.createTextInFolder(
        'Fake backed-up note',
        work.id,
      );
      await source.setItemTopics(note.id, [topic.id]);
      final encoded = await NotesBackupCodec.encode(
        await source.backupSnapshot(),
        'fake long passphrase for test',
      );
      final decoded = await NotesBackupCodec.decode(
        encoded,
        'fake long passphrase for test',
      );
      await target.restoreBackupSnapshot(
        decoded.archiveId,
        decoded.notes,
        decoded.bin,
        collections: decoded.collections,
      );
      final restored = (await target.listItems()).single;
      expect(restored.body, 'Fake backed-up note');
      expect((await target.listCollections('folder')).last.name, 'Work');
      expect(restored.folderId, isNot(LocalItemRepository.inboxFolderId));
      expect(restored.topicIds, hasLength(1));
      await source.close();
      await target.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('offline folder choices retain both recoverable note copies', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-folder-race-',
    );
    try {
      final a = await LocalItemRepository.openAt('${directory.path}/a.sqlite');
      final b = await LocalItemRepository.openAt('${directory.path}/b.sqlite');
      final aId = await a.localDeviceId();
      final bId = await b.localDeviceId();
      await a.trustOwnDevice(bId);
      await b.trustOwnDevice(aId);
      final work = await a.createCollection('folder', 'Work');
      final home = await a.createCollection('folder', 'Home');
      final note = await a.createText('Fake competing folder note');
      final initial = await a.localChangesAfter(0);
      await b.applyAuthenticatedChanges(aId, initial);
      await a.recordAuthenticatedAcknowledgment(bId, initial.last.sequence);
      await a.moveItemToFolder(note.id, work.id);
      await b.moveItemToFolder(note.id, home.id);
      await b.applyAuthenticatedChanges(aId, await a.localChangesAfter(0));
      final kept = await b.listItems();
      expect(kept, hasLength(2));
      expect(kept.map((item) => item.folderId).toSet(), {work.id, home.id});
      expect(kept.every((item) => item.body == note.body), isTrue);
      await a.close();
      await b.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('v13 hierarchical topics belong to parent folder and locked folders stay isolated', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-folder-lock-',
    );
    try {
      final repo = await LocalItemRepository.openAt(
        '${directory.path}/items.sqlite',
      );
      final work = await repo.createCollection('folder', 'Work');
      final secret = await repo.createCollection(
        'folder',
        'Secret',
        isLocked: true,
      );
      final sprint = await repo.createCollection(
        'topic',
        'Sprint',
        parentFolderId: work.id,
      );
      final secretTopic = await repo.createCollection(
        'topic',
        'Keys',
        parentFolderId: secret.id,
      );
      expect(sprint.parentFolderId, work.id);
      expect(secretTopic.parentFolderId, secret.id);
      expect(
        (await repo.listCollections(
          'topic',
          parentFolderId: work.id,
        )).map((t) => t.id),
        [sprint.id],
      );

      final workNote = await repo.createTextInFolder('Public plan', work.id);
      final secretNote = await repo.createTextInFolder(
        'Private detail',
        secret.id,
      );

      // Locked folder notes are excluded from All notes, default queries, and peer journal.
      expect((await repo.listItems()).map((i) => i.id), [workNote.id]);
      expect(await repo.listCollectionItems(folderId: secret.id), isEmpty);
      expect(
        (await repo.listCollectionItems(
          folderId: secret.id,
          allowLocked: true,
        )).map((i) => i.id),
        [secretNote.id],
      );

      final changesBeforePaste = await repo.localChangesAfter(0);
      expect(
        changesBeforePaste.map((c) => c.snapshot['body']).whereType<String>(),
        allOf(contains('Public plan'), isNot(contains('Private detail'))),
      );
      expect(
        changesBeforePaste.map((c) => c.itemId),
        isNot(contains(secretNote.id)),
      );

      // Pasting identical text to an item inside a locked folder does not leak its existence.
      expect(await repo.pasteTextIfAbsent('Private detail'), isTrue);

      // Deleting a secret note hides it from Recycle Bin while folder stays locked.
      await repo.delete(secretNote.id);
      expect(await repo.listBin(), isEmpty);
      await repo.setFolderLocked(secret.id, locked: false);
      expect((await repo.listBin()).map((b) => b.id), [secretNote.id]);

      await repo.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
