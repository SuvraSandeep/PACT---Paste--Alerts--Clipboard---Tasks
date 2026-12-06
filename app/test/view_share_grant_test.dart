import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('one selected note is available only to its verified person', () async {
    final directory = await Directory.systemTemp.createTemp('pact-view-grant-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      final repository = await LocalItemRepository.openAt(path);
      final selected = await repository.createText('Fake weekend plan');
      final private = await repository.createText('Private fake note');
      await repository.trustPerson('alex-device');
      await repository.trustPerson('sam-device');
      await repository.trustOwnDevice('my-laptop');
      final now = DateTime.utc(2026, 12, 3, 12);

      await expectLater(
        repository.grantViewAccess(
          itemId: selected.id,
          personPeerId: 'my-laptop',
          expiresAt: now.add(const Duration(days: 1)),
          now: now,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.grantViewAccess(
          itemId: selected.id,
          personPeerId: 'unknown-device',
          expiresAt: now.add(const Duration(days: 1)),
          now: now,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.grantViewAccess(
          itemId: selected.id,
          personPeerId: 'alex-device',
          expiresAt: now.add(const Duration(days: 31)),
          now: now,
        ),
        throwsArgumentError,
      );
      final grant = await repository.grantViewAccess(
        itemId: selected.id,
        personPeerId: 'alex-device',
        expiresAt: now.add(const Duration(days: 1)),
        now: now,
      );
      expect(grant.itemId, selected.id);
      expect(grant.peerId, 'alex-device');
      expect(
        (await repository.activeViewGrantsForNote(selected.id, now: now)),
        hasLength(1),
      );
      expect(
        await repository.activeViewGrantsForNote(private.id, now: now),
        isEmpty,
      );
      expect(
        (await repository.viewableNoteForGrant(
          grantId: grant.id,
          personPeerId: 'alex-device',
          now: now,
        ))?.body,
        'Fake weekend plan',
      );
      expect(
        await repository.viewableNoteForGrant(
          grantId: grant.id,
          personPeerId: 'sam-device',
          now: now,
        ),
        isNull,
      );
      await expectLater(
        repository.grantViewAccess(
          itemId: selected.id,
          personPeerId: 'alex-device',
          expiresAt: now.add(const Duration(days: 2)),
          now: now,
        ),
        throwsStateError,
      );
      await repository.close();

      sqfliteFfiInit();
      final database = await databaseFactoryFfi.openDatabase(path);
      final metadata = (await database.query('view_share_grants')).single;
      expect(metadata.keys, isNot(contains('body')));
      expect(metadata['role'], 'view');
      await database.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('expiry, edits, deletion and revocation stop later access', () async {
    final directory = await Directory.systemTemp.createTemp('pact-view-stop-');
    try {
      final repository = await LocalItemRepository.openAt(
        '${directory.path}${Platform.pathSeparator}items.sqlite',
      );
      try {
        await repository.trustPerson('alex-device');
        final note = await repository.createText('Fake plan');
        final now = DateTime.utc(2026, 12, 3, 12);
        final first = await repository.grantViewAccess(
          itemId: note.id,
          personPeerId: 'alex-device',
          expiresAt: now.add(const Duration(hours: 1)),
          now: now,
        );
        expect(
          await repository.viewableNoteForGrant(
            grantId: first.id,
            personPeerId: 'alex-device',
            now: now.add(const Duration(hours: 1)),
          ),
          isNull,
        );
        final later = now.add(const Duration(hours: 2));
        final second = await repository.grantViewAccess(
          itemId: note.id,
          personPeerId: 'alex-device',
          expiresAt: later.add(const Duration(days: 1)),
          now: later,
        );
        expect(second.id, isNot(first.id));
        expect(await repository.revokeViewGrant(first.id, now: later), isFalse);

        await repository.updateText(note.id, 'Changed fake plan');
        expect(
          await repository.viewableNoteForGrant(
            grantId: second.id,
            personPeerId: 'alex-device',
            now: later,
          ),
          isNull,
        );
        final third = await repository.grantViewAccess(
          itemId: note.id,
          personPeerId: 'alex-device',
          expiresAt: later.add(const Duration(days: 1)),
          now: later,
        );
        expect(await repository.revokeViewGrant(third.id, now: later), isTrue);
        expect(await repository.revokeViewGrant(third.id, now: later), isFalse);

        final fourth = await repository.grantViewAccess(
          itemId: note.id,
          personPeerId: 'alex-device',
          expiresAt: later.add(const Duration(days: 1)),
          now: later,
        );
        await repository.delete(note.id);
        expect(
          await repository.viewableNoteForGrant(
            grantId: fourth.id,
            personPeerId: 'alex-device',
            now: later,
          ),
          isNull,
        );
        await expectLater(
          repository.grantViewAccess(
            itemId: note.id,
            personPeerId: 'alex-device',
            expiresAt: later.add(const Duration(days: 1)),
            now: later,
          ),
          throwsStateError,
        );
        final next = await repository.createText('Another fake plan');
        final fifth = await repository.grantViewAccess(
          itemId: next.id,
          personPeerId: 'alex-device',
          expiresAt: later.add(const Duration(days: 1)),
          now: later,
        );
        await repository.revokePeer('alex-device');
        await repository.trustPerson('alex-device');
        expect(
          await repository.viewableNoteForGrant(
            grantId: fifth.id,
            personPeerId: 'alex-device',
            now: later,
          ),
          isNull,
        );
      } finally {
        await repository.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('v8 database adds empty grant schema without changing notes', () async {
    final directory = await Directory.systemTemp.createTemp('pact-v8-grants-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      final original = await LocalItemRepository.openAt(path);
      final note = await original.createText('Keep fake note');
      await original.trustPerson('alex-device');
      await original.close();
      sqfliteFfiInit();
      final legacy = await databaseFactoryFfi.openDatabase(path);
      await legacy.execute('DROP TRIGGER revoke_view_grants_on_body_change');
      await legacy.execute('DROP TRIGGER revoke_view_grants_on_note_delete');
      await legacy.execute('DROP TABLE view_share_grants');
      await legacy.execute('PRAGMA user_version = 8');
      await legacy.close();

      final upgraded = await LocalItemRepository.openAt(path);
      expect((await upgraded.listItems()).single.id, note.id);
      expect(
        await upgraded.peerRelationship('alex-device'),
        PeerRelationship.person,
      );
      expect(await upgraded.activeViewGrantsForNote(note.id), isEmpty);
      await upgraded.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
