import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'clipboard paste is idempotent for active notes and ignores Bin copies',
    () async {
      final directory = await Directory.systemTemp.createTemp('pact-paste-');
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        final repository = await LocalItemRepository.openAt(path);
        final results = await Future.wait([
          repository.pasteTextIfAbsent('  Fake clipboard text  '),
          repository.pasteTextIfAbsent('Fake clipboard text'),
        ]);
        expect(results.where((saved) => saved), hasLength(1));
        expect(await repository.listItems(), hasLength(1));
        expect(await repository.localChangesAfter(0), hasLength(1));

        final first = (await repository.listItems()).single;
        await repository.delete(first.id);
        expect(
          await repository.pasteTextIfAbsent('Fake clipboard text'),
          isTrue,
        );
        expect((await repository.listItems()).single.id, isNot(first.id));
        expect(await repository.localChangesAfter(0), hasLength(3));
        await repository.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('v3 install upgrades to v8 without losing active notes', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-v3-bin-upgrade-',
    );
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      final original = await LocalItemRepository.openAt(path);
      final saved = await original.createText('Keep through upgrade');
      await original.close();
      sqfliteFfiInit();
      final legacy = await databaseFactoryFfi.openDatabase(path);
      await legacy.execute('DROP TABLE recycle_bin');
      await legacy.execute('DROP INDEX IF EXISTS recycle_bin_expiry');
      await legacy.execute('DROP TABLE peer_note_snapshots');
      await legacy.execute('DROP TABLE peer_snapshot_state');
      await legacy.execute('DROP TABLE imported_backups');
      await legacy.execute('DROP TABLE tasks');
      await legacy.execute('DROP INDEX IF EXISTS tasks_active_order');
      await legacy.execute('PRAGMA user_version = 3');
      await legacy.close();
      final upgraded = await LocalItemRepository.openAt(path);
      expect((await upgraded.listItems()).single.id, saved.id);
      expect(await upgraded.listBin(), isEmpty);
      await upgraded.delete(saved.id);
      expect((await upgraded.listBin()).single.body, 'Keep through upgrade');
      await upgraded.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test(
    'v5 install adds backup tracking and tasks without changing notes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-v5-upgrade-',
      );
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        final original = await LocalItemRepository.openAt(path);
        final saved = await original.createText('Keep through v6');
        await original.close();
        sqfliteFfiInit();
        final legacy = await databaseFactoryFfi.openDatabase(path);
        await legacy.execute('DROP TABLE imported_backups');
        await legacy.execute('DROP TABLE tasks');
        await legacy.execute('DROP INDEX IF EXISTS tasks_active_order');
        await legacy.execute('PRAGMA user_version = 5');
        await legacy.close();
        final upgraded = await LocalItemRepository.openAt(path);
        expect((await upgraded.listItems()).single.id, saved.id);
        expect((await upgraded.backupSnapshot())['notes'], hasLength(1));
        await upgraded.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test(
    'v7 pairing migrates as own device without losing notes or trust',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-v7-peer-upgrade-',
      );
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        final original = await LocalItemRepository.openAt(path);
        final saved = await original.createText('Keep my note');
        await original.trustOwnDevice(
          'existing-device',
          actorId: 'existing-actor',
        );
        await original.close();

        sqfliteFfiInit();
        final legacy = await databaseFactoryFfi.openDatabase(path);
        await legacy.execute(
          'ALTER TABLE trusted_peers DROP COLUMN relationship',
        );
        await legacy.execute('PRAGMA user_version = 7');
        await legacy.close();

        final upgraded = await LocalItemRepository.openAt(path);
        expect((await upgraded.listItems()).single.id, saved.id);
        expect(
          await upgraded.peerRelationship('existing-device'),
          PeerRelationship.ownDevice,
        );
        expect(
          await upgraded.personalSyncActorId('existing-device'),
          'existing-actor',
        );
        expect(
          (await upgraded.listOwnDevices()).single.peerId,
          'existing-device',
        );
        await upgraded.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'person identity cannot use the personal note journal or snapshots',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-person-boundary-',
      );
      try {
        final repository = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}items.sqlite',
        );
        try {
          await repository.createText('Personal fake note');
          await repository.trustPerson(
            'friend-device',
            actorId: 'friend-actor',
          );
          expect(
            await repository.peerRelationship('friend-device'),
            PeerRelationship.person,
          );
          expect(await repository.isOwnDevice('friend-device'), isFalse);
          expect(await repository.personalSyncActorId('friend-device'), isNull);
          expect(await repository.listOwnDevices(), isEmpty);
          await expectLater(
            repository.applyAuthenticatedChanges('friend-actor', []),
            throwsStateError,
          );
          await expectLater(
            repository.recordAuthenticatedAcknowledgment('friend-actor', 0),
            throwsStateError,
          );
          final digest = (await repository.textInventory()).digest;
          await expectLater(
            repository.recordVerifiedPeerSnapshot('friend-device', digest),
            throwsStateError,
          );
          expect(await repository.peerSnapshotFor('friend-device'), isNull);
          expect(await repository.latestTrustedPeerSnapshot(), isNull);
          await expectLater(
            repository.trustOwnDevice('friend-device', actorId: 'friend-actor'),
            throwsStateError,
          );
        } finally {
          await repository.close();
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('local bin survives restart, restores as a new synced note, and never reaches peer bin', () async {
    final directory = await Directory.systemTemp.createTemp('pact-bin-test-');
    try {
      final aPath = '${directory.path}${Platform.pathSeparator}a.sqlite';
      final bPath = '${directory.path}${Platform.pathSeparator}b.sqlite';
      var a = await LocalItemRepository.openAt(aPath);
      final b = await LocalItemRepository.openAt(bPath);
      final actor = await a.localDeviceId();
      await b.trustOwnDevice(actor);
      final note = await a.createText('Recover my text');
      await b.applyAuthenticatedChanges(actor, await a.localChangesAfter(0));
      await a.delete(note.id);
      final deletion = (await a.localChangesAfter(1)).single;
      expect(deletion.snapshot['body'], '');
      await b.applyAuthenticatedChanges(actor, [deletion]);
      expect(await b.listBin(), isEmpty);
      expect((await a.listBin()).single.body, 'Recover my text');
      expect(
        (await a.textInventory()).digest,
        (await b.textInventory()).digest,
      );
      await a.close();
      a = await LocalItemRepository.openAt(aPath);
      expect((await a.listBin()).single.body, 'Recover my text');
      final restored = await a.restoreFromBin(note.id);
      expect(restored.id, isNot(note.id));
      expect((await a.listItems()).single.body, 'Recover my text');
      expect(await a.listBin(), isEmpty);
      await b.applyAuthenticatedChanges(actor, await a.localChangesAfter(2));
      expect((await b.listItems()).single.body, 'Recover my text');
      expect(await b.listBin(), isEmpty);
      await a.close();
      await b.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'bin expires at 30 days and permanent delete affects only the local copy',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-bin-expiry-',
      );
      try {
        final repository = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}items.sqlite',
        );
        final first = await repository.createText('First');
        await repository.delete(first.id);
        final deletion = (await repository.listBin()).single.deletedAt;
        await repository.purgeExpiredBin(
          now: deletion.add(const Duration(days: 29)),
        );
        expect((await repository.listBin()).length, 1);
        await repository.purgeExpiredBin(
          now: deletion.add(const Duration(days: 30)),
        );
        expect(await repository.listBin(), isEmpty);
        final second = await repository.createText('Second');
        await repository.delete(second.id);
        await repository.deleteForever(second.id);
        expect(await repository.listBin(), isEmpty);
        expect((await repository.localChangesAfter(0)).length, 4);
        final third = await repository.createText('Third');
        final fourth = await repository.createText('Fourth');
        await repository.delete(third.id);
        await repository.delete(fourth.id);
        expect(await repository.restoreAllFromBin(), 2);
        expect(await repository.listBin(), isEmpty);
        expect(
          (await repository.listItems()).map((item) => item.body).toSet(),
          {'Third', 'Fourth'},
        );
        await repository.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test('text survives restart; search, pin, and deletion persist', () async {
    final directory = await Directory.systemTemp.createTemp('pact-inbox-test-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      var repository = await LocalItemRepository.openAt(path);
      final first = await repository.createText('A saved thought');
      await repository.createText('Another item');
      expect((await repository.listItems()).length, 2);
      expect((await repository.listItems(query: 'SAVED')).single.id, first.id);
      await repository.setPinned(first.id, pinned: true);
      await repository.close();

      repository = await LocalItemRepository.openAt(path);
      final reopened = await repository.listItems();
      expect(reopened.first.id, first.id);
      expect(reopened.first.isPinned, isTrue);
      await repository.delete(first.id);
      expect((await repository.listItems()).length, 1);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('blank and oversized text never enter the database', () async {
    final directory = await Directory.systemTemp.createTemp('pact-input-test-');
    try {
      final repository = await LocalItemRepository.openAt(
        '${directory.path}${Platform.pathSeparator}items.sqlite',
      );
      await expectLater(repository.createText('  '), throwsArgumentError);
      await expectLater(
        repository.createText('x' * (LocalItemRepository.maxBodyLength + 1)),
        throwsArgumentError,
      );
      expect(await repository.listItems(), isEmpty);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'note edits are journaled and invalid edits leave content intact',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-edit-test-',
      );
      try {
        final repository = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}items.sqlite',
        );
        final item = await repository.createText('Original note');
        final before = await repository.textInventory();
        await repository.updateText(item.id, 'Edited note');
        expect((await repository.listItems()).single.body, 'Edited note');
        expect((await repository.localChangesAfter(0)).length, 2);
        expect((await repository.textInventory()).digest, isNot(before.digest));
        await expectLater(
          repository.updateText(item.id, '   '),
          throwsArgumentError,
        );
        expect((await repository.localChangesAfter(0)).length, 2);
        expect((await repository.listItems()).single.body, 'Edited note');
        await repository.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'change journal survives restart and failed edits add nothing',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-journal-test-',
      );
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        var repository = await LocalItemRepository.openAt(path);
        final deviceId = await repository.localDeviceId();
        final item = await repository.createText('Sync me later');
        await repository.setPinned(item.id, pinned: true);
        await expectLater(
          repository.setPinned('missing-item', pinned: true),
          throwsStateError,
        );
        await repository.delete(item.id);
        await repository.close();

        repository = await LocalItemRepository.openAt(path);
        expect(await repository.localDeviceId(), deviceId);
        final changes = await repository.localChangesAfter(0);
        expect(changes.map((change) => change.sequence), [1, 2, 3]);
        expect(changes.map((change) => change.action), [
          'upsert',
          'upsert',
          'delete',
        ]);
        expect(changes.every((change) => change.actorId == deviceId), isTrue);
        expect(changes.every((change) => change.itemId == item.id), isTrue);
        expect(changes.first.snapshot['body'], 'Sync me later');
        expect(changes[1].snapshot['is_pinned'], 1);
        expect(changes.last.snapshot['deleted_at'], isA<int>());
        expect((await repository.localChangesAfter(1)).length, 2);
        expect(await repository.listItems(), isEmpty);
        await repository.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('v1 database upgrades with one replayable snapshot per item', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-upgrade-test-',
    );
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      sqfliteFfiInit();
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (database, _) async {
            await database.execute('''
              CREATE TABLE items (
                id TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                body TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER,
                is_pinned INTEGER NOT NULL DEFAULT 0
              )
            ''');
            await database.insert('items', {
              'id': 'legacy-1',
              'kind': 'text',
              'body': 'Keep this item',
              'created_at': 1000,
              'updated_at': 1000,
              'is_pinned': 1,
            });
            await database.insert('items', {
              'id': 'legacy-2',
              'kind': 'text',
              'body': 'Deleted earlier',
              'created_at': 2000,
              'updated_at': 3000,
              'deleted_at': 3000,
              'is_pinned': 0,
            });
          },
        ),
      );
      await legacy.close();

      var repository = await LocalItemRepository.openAt(path);
      expect((await repository.listItems()).single.body, 'Keep this item');
      var changes = await repository.localChangesAfter(0);
      expect(changes.map((change) => change.sequence), [1, 2]);
      expect(changes.map((change) => change.action), ['upsert', 'delete']);
      expect(changes.last.snapshot['deleted_at'], 3000);
      await repository.close();

      repository = await LocalItemRepository.openAt(path);
      changes = await repository.localChangesAfter(0);
      expect(changes.length, 2);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'two stores replay, retry, delete, and acknowledge after restart',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-replica-test-',
      );
      try {
        final firstPath =
            '${directory.path}${Platform.pathSeparator}first.sqlite';
        final secondPath =
            '${directory.path}${Platform.pathSeparator}second.sqlite';
        var first = await LocalItemRepository.openAt(firstPath);
        var second = await LocalItemRepository.openAt(secondPath);
        final firstId = await first.localDeviceId();
        final secondId = await second.localDeviceId();
        await first.trustOwnDevice(secondId);
        await second.trustOwnDevice(firstId);
        final item = await first.createText('From Android');
        final sent = await first.localChangesAfter(0);
        expect(await second.applyAuthenticatedChanges(firstId, sent), 1);
        expect((await second.listItems()).single.body, 'From Android');
        expect(await second.applyAuthenticatedChanges(firstId, sent), 1);
        expect((await second.listItems()).length, 1);
        await first.recordAuthenticatedAcknowledgment(secondId, 1);
        await second.close();
        second = await LocalItemRepository.openAt(secondPath);
        expect(await second.receivedSequence(firstId), 1);
        expect(await first.acknowledgedLocalSequence(secondId), 1);
        await second.createText('From Windows');
        expect(
          await first.applyAuthenticatedChanges(
            secondId,
            await second.localChangesAfter(0),
          ),
          1,
        );
        expect((await first.listItems()).length, 2);
        await first.delete(item.id);
        expect(
          await second.applyAuthenticatedChanges(
            firstId,
            await first.localChangesAfter(1),
          ),
          2,
        );
        expect((await second.listItems()).single.body, 'From Windows');
        await expectLater(
          second.trustOwnDevice(firstId, actorId: 'changed-actor'),
          throwsStateError,
        );
        await second.revokePeer(firstId);
        expect(await second.isOwnDevice(firstId), isFalse);
        await expectLater(
          second.applyAuthenticatedChanges(firstId, sent),
          throwsStateError,
        );
        await second.trustOwnDevice(firstId);
        expect(await second.receivedSequence(firstId), 2);
        expect(await second.applyAuthenticatedChanges(firstId, sent), 2);
        await first.close();
        await second.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('gap and invalid payload roll back the whole batch', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-reject-test-',
    );
    try {
      final sender = await LocalItemRepository.openAt(
        '${directory.path}${Platform.pathSeparator}sender.sqlite',
      );
      final receiver = await LocalItemRepository.openAt(
        '${directory.path}${Platform.pathSeparator}receiver.sqlite',
      );
      final actor = await sender.localDeviceId();
      await receiver.trustOwnDevice(actor);
      await sender.trustOwnDevice(actor);
      await sender.createText('Good');
      await sender.createText('Second');
      final changes = await sender.localChangesAfter(0);
      await expectLater(
        receiver.applyAuthenticatedChanges(actor, [changes[1]]),
        throwsStateError,
      );
      expect(await receiver.receivedSequence(actor), 0);
      final invalid = LocalChange(
        actorId: actor,
        sequence: 2,
        itemId: changes[1].itemId,
        action: 'upsert',
        snapshot: {...changes[1].snapshot, 'body': 'x' * 20001},
      );
      await expectLater(
        receiver.applyAuthenticatedChanges(actor, [changes[0], invalid]),
        throwsFormatException,
      );
      expect(await receiver.listItems(), isEmpty);
      expect(await receiver.receivedSequence(actor), 0);
      await expectLater(
        receiver.applyAuthenticatedChanges('impostor', changes),
        throwsFormatException,
      );
      await expectLater(
        sender.recordAuthenticatedAcknowledgment(actor, 3),
        throwsStateError,
      );
      await sender.close();
      await receiver.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('v2 journal upgrades to v3 without losing an existing item', () async {
    final directory = await Directory.systemTemp.createTemp('pact-v2-upgrade-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      sqfliteFfiInit();
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (database, _) async {
            await database.execute('''CREATE TABLE items (
          id TEXT PRIMARY KEY, kind TEXT NOT NULL, body TEXT NOT NULL,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
          deleted_at INTEGER, is_pinned INTEGER NOT NULL DEFAULT 0)''');
            await database.execute('''CREATE TABLE local_identity (
          singleton INTEGER PRIMARY KEY, device_id TEXT NOT NULL,
          next_seq INTEGER NOT NULL)''');
            await database.execute('''CREATE TABLE local_operations (
          actor_id TEXT NOT NULL, actor_seq INTEGER NOT NULL,
          entity_id TEXT NOT NULL, action TEXT NOT NULL,
          snapshot_json TEXT NOT NULL, created_at INTEGER NOT NULL,
          PRIMARY KEY(actor_id, actor_seq))''');
            await database.insert('local_identity', {
              'singleton': 1,
              'device_id': 'old-actor',
              'next_seq': 2,
            });
            await database.insert('items', {
              'id': 'old-item',
              'kind': 'text',
              'body': 'Keep v2 data',
              'created_at': 1,
              'updated_at': 1,
              'is_pinned': 0,
            });
            await database.insert('local_operations', {
              'actor_id': 'old-actor',
              'actor_seq': 1,
              'entity_id': 'old-item',
              'action': 'upsert',
              'snapshot_json':
                  '{"schema":1,"id":"old-item","kind":"text",'
                  '"body":"Keep v2 data","created_at":1,"updated_at":1,'
                  '"deleted_at":null,"is_pinned":0}',
              'created_at': 1,
            });
          },
        ),
      );
      await legacy.close();
      final upgraded = await LocalItemRepository.openAt(path);
      expect((await upgraded.listItems()).single.body, 'Keep v2 data');
      expect((await upgraded.localChangesAfter(0)).single.sequence, 1);
      await upgraded.createText('Another');
      expect((await upgraded.localChangesAfter(0)).length, 2);
      await upgraded.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test(
    'sequential cross-device edit does not create a conflict copy',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-sequential-',
      );
      try {
        final a = await LocalItemRepository.openAt(
          '${directory.path}/a.sqlite',
        );
        final b = await LocalItemRepository.openAt(
          '${directory.path}/b.sqlite',
        );
        final aId = await a.localDeviceId();
        final bId = await b.localDeviceId();
        await a.trustOwnDevice(bId);
        await b.trustOwnDevice(aId);
        final note = await a.createText('Base');
        await b.applyAuthenticatedChanges(aId, await a.localChangesAfter(0));
        await a.recordAuthenticatedAcknowledgment(bId, 1);
        await b.updateText(note.id, 'Sequential edit');
        final changes = await b.localChangesAfter(0);
        expect(changes.single.snapshot['schema'], 3);
        expect(changes.single.snapshot['base_actor'], aId);
        expect(changes.single.snapshot['base_seq'], 1);
        await a.applyAuthenticatedChanges(bId, changes);
        expect((await a.listItems()).map((item) => item.body), [
          'Sequential edit',
        ]);
        expect(await a.textInventory(), await b.textInventory());
        await a.close();
        await b.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'competing offline edits keep both bodies and converge after retry',
    () async {
      final directory = await Directory.systemTemp.createTemp('pact-conflict-');
      try {
        final aPath = '${directory.path}/a.sqlite';
        final bPath = '${directory.path}/b.sqlite';
        var a = await LocalItemRepository.openAt(aPath);
        var b = await LocalItemRepository.openAt(bPath);
        final aId = await a.localDeviceId();
        final bId = await b.localDeviceId();
        await a.trustOwnDevice(bId);
        await b.trustOwnDevice(aId);
        final note = await a.createText('Base');
        await b.applyAuthenticatedChanges(aId, await a.localChangesAfter(0));
        await a.recordAuthenticatedAcknowledgment(bId, 1);
        await a.updateText(note.id, 'A offline edit');
        await b.updateText(note.id, 'B offline edit');
        final aEdit = await a.localChangesAfter(1);
        final bEdit = await b.localChangesAfter(0);
        await a.applyAuthenticatedChanges(bId, bEdit);
        await b.applyAuthenticatedChanges(aId, aEdit);
        final aRecovered = await a.localChangesAfter(2);
        final bRecovered = await b.localChangesAfter(1);
        expect(aRecovered, hasLength(1));
        expect(bRecovered, hasLength(1));
        expect(aRecovered.single.itemId, bRecovered.single.itemId);
        expect(aRecovered.single.itemId, startsWith('conflict-'));
        await a.applyAuthenticatedChanges(bId, bRecovered);
        await b.applyAuthenticatedChanges(aId, aRecovered);
        expect((await a.listItems()).map((item) => item.body).toSet(), {
          'A offline edit',
          'B offline edit',
        });
        expect((await b.listItems()).map((item) => item.body).toSet(), {
          'A offline edit',
          'B offline edit',
        });
        expect(await a.textInventory(), await b.textInventory());
        await a.applyAuthenticatedChanges(bId, await b.localChangesAfter(0));
        await b.applyAuthenticatedChanges(aId, await a.localChangesAfter(0));
        expect((await a.listItems()), hasLength(2));
        await a.close();
        await b.close();
        a = await LocalItemRepository.openAt(aPath);
        b = await LocalItemRepository.openAt(bPath);
        expect((await a.listItems()), hasLength(2));
        expect(await a.textInventory(), await b.textInventory());
        await a.close();
        await b.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test('edit racing deletion keeps the edit as a recovered note', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-delete-edit-',
    );
    try {
      final a = await LocalItemRepository.openAt('${directory.path}/a.sqlite');
      final b = await LocalItemRepository.openAt('${directory.path}/b.sqlite');
      final aId = await a.localDeviceId();
      final bId = await b.localDeviceId();
      await a.trustOwnDevice(bId);
      await b.trustOwnDevice(aId);
      final note = await a.createText('Base');
      await b.applyAuthenticatedChanges(aId, await a.localChangesAfter(0));
      await a.recordAuthenticatedAcknowledgment(bId, 1);
      await a.delete(note.id);
      await b.updateText(note.id, 'Keep my offline edit');
      final deletion = await a.localChangesAfter(1);
      final edit = await b.localChangesAfter(0);
      await a.applyAuthenticatedChanges(bId, edit);
      await b.applyAuthenticatedChanges(aId, deletion);
      final aRecovery = await a.localChangesAfter(2);
      final bRecovery = await b.localChangesAfter(1);
      expect(aRecovery.single.itemId, bRecovery.single.itemId);
      await a.applyAuthenticatedChanges(bId, bRecovery);
      await b.applyAuthenticatedChanges(aId, aRecovery);
      expect((await a.listItems()).single.body, 'Keep my offline edit');
      expect((await b.listItems()).single.isConflictCopy, isTrue);
      expect((await a.listBin()).single.body, 'Base');
      expect(await b.listBin(), isEmpty);
      expect(await a.textInventory(), await b.textInventory());
      await a.close();
      await b.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('invalid revision metadata rolls back the received batch', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-invalid-base-',
    );
    try {
      final a = await LocalItemRepository.openAt('${directory.path}/a.sqlite');
      final b = await LocalItemRepository.openAt('${directory.path}/b.sqlite');
      final aId = await a.localDeviceId();
      await b.trustOwnDevice(aId);
      final note = await a.createText('Base');
      final original = (await a.localChangesAfter(0)).single;
      final invalid = LocalChange(
        actorId: original.actorId,
        sequence: original.sequence,
        itemId: original.itemId,
        action: original.action,
        snapshot: {...original.snapshot, 'base_seq': 'wrong'},
      );
      await expectLater(
        b.applyAuthenticatedChanges(aId, [invalid]),
        throwsFormatException,
      );
      expect(await b.receivedSequence(aId), 0);
      expect(await b.listItems(), isEmpty);
      await b.applyAuthenticatedChanges(aId, [original]);
      expect((await b.listItems()).single.id, note.id);
      await a.close();
      await b.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
